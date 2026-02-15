#!/bin/bash
set -e

echo "Starting Google Cloud Continuous Delivery Setup..."

# -----------------------------
# Detect Zone
# -----------------------------
ZONE=$(gcloud compute project-info describe \
--format="value(commonInstanceMetadata.items[google-compute-default-zone])" 2>/dev/null)

if [ -z "$ZONE" ]; then
  read -p "Enter Compute Zone (e.g., us-central1-a): " ZONE
fi
export ZONE
echo "Using Zone: $ZONE"

# -----------------------------
# Detect Region
# -----------------------------
REGION=$(gcloud compute project-info describe \
--format="value(commonInstanceMetadata.items[google-compute-default-region])" 2>/dev/null)

if [ -z "$REGION" ]; then
  REGION="${ZONE%-*}"
fi

if [ -z "$REGION" ]; then
  read -p "Enter Compute Region (e.g., us-central1): " REGION
fi

export REGION
echo "Using Region: $REGION"

# -----------------------------
# Project ID
# -----------------------------
PROJECT_ID=$(gcloud config get-value project)
export PROJECT_ID
echo "Project ID: $PROJECT_ID"

gcloud config set compute/region $REGION
gcloud config set deploy/region $REGION

# -----------------------------
# Enable Required Services
# -----------------------------
echo "Enabling required services..."
gcloud services enable \
container.googleapis.com \
clouddeploy.googleapis.com \
artifactregistry.googleapis.com \
cloudbuild.googleapis.com

sleep 20

# -----------------------------
# Create GKE Clusters
# -----------------------------
echo "Creating GKE clusters..."
for CLUSTER in test staging prod
do
  gcloud container clusters create $CLUSTER \
    --node-locations=$ZONE \
    --num-nodes=1 \
    --async
done

echo "Waiting for clusters to be RUNNING..."
while true; do
  STATUS=$(gcloud container clusters list --format="value(status)" | grep -v RUNNING || true)
  if [ -z "$STATUS" ]; then
    break
  fi
  sleep 15
done
echo "Clusters ready."

# -----------------------------
# Create Artifact Registry
# -----------------------------
echo "Creating Artifact Registry repository..."
gcloud artifacts repositories create web-app \
--repository-format=docker \
--location=$REGION \
--description="Docker repository"

# -----------------------------
# Clone Tutorial Repository
# -----------------------------
cd ~
git clone https://github.com/GoogleCloudPlatform/cloud-deploy-tutorials.git
cd cloud-deploy-tutorials
git checkout c3cae80 --quiet
cd tutorials/base

# -----------------------------
# Generate Skaffold Config
# -----------------------------
envsubst < clouddeploy-config/skaffold.yaml.template > web/skaffold.yaml

# -----------------------------
# Ensure Cloud Build Bucket Exists
# -----------------------------
if ! gsutil ls "gs://${PROJECT_ID}_cloudbuild/" &>/dev/null; then
  gsutil mb -p "${PROJECT_ID}" -l "${REGION}" -b on "gs://${PROJECT_ID}_cloudbuild/"
fi

# -----------------------------
# Build Application
# -----------------------------
cd web
skaffold build --interactive=false \
--default-repo $REGION-docker.pkg.dev/$PROJECT_ID/web-app \
--file-output artifacts.json
cd ..

# -----------------------------
# Apply Delivery Pipeline
# -----------------------------
cp clouddeploy-config/delivery-pipeline.yaml.template \
clouddeploy-config/delivery-pipeline.yaml

gcloud beta deploy apply \
--file=clouddeploy-config/delivery-pipeline.yaml

# -----------------------------
# Configure Targets
# -----------------------------
for TARGET in test staging prod
do
  envsubst < clouddeploy-config/target-$TARGET.yaml.template \
  > clouddeploy-config/target-$TARGET.yaml

  gcloud beta deploy apply \
  --file=clouddeploy-config/target-$TARGET.yaml \
  --region=$REGION \
  --project=$PROJECT_ID
done

# -----------------------------
# Get Credentials
# -----------------------------
for CLUSTER in test staging prod
do
  gcloud container clusters get-credentials $CLUSTER --region $REGION
  kubectl config rename-context \
  gke_${PROJECT_ID}_${REGION}_${CLUSTER} $CLUSTER
done

# -----------------------------
# Create Release
# -----------------------------
gcloud beta deploy releases create web-app-001 \
  --delivery-pipeline web-app \
  --build-artifacts web/artifacts.json \
  --source web/ \
  --region=$REGION \
  --project=$PROJECT_ID

echo "Release created successfully."

echo "Deployment pipeline setup complete."
