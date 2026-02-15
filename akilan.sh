#!/bin/bash

clear
echo "========================================="
echo "   Cloud Spanner Setup Script - Akilan"
echo "========================================="
echo ""

# ======================
#  DATABASE OPERATIONS
# ======================

echo "Creating Portfolios..."

declare -A PORTFOLIOS=(
    [1]="Banking,Bnkg,All Banking Business"
    [2]="Asset Growth,AsstGrwth,All Asset Focused Products"
    [3]="Insurance,Ins,All Insurance Focused Products"
)

for id in "${!PORTFOLIOS[@]}"; do
    IFS=',' read -r name short info <<< "${PORTFOLIOS[$id]}"
    gcloud spanner databases execute-sql banking-ops-db \
        --instance=banking-ops-instance \
        --sql="INSERT INTO Portfolio (PortfolioId, Name, ShortName, PortfolioInfo) VALUES ($id, '$name', '$short', '$info')"
done

echo "Portfolios created successfully"
echo ""
