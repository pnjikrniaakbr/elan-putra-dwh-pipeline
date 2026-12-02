<div align="center">

<img src="https://github.com/user-attachments/assets/e8dff9b1-6ad7-42b1-beb4-83a58de6d812" width="180" alt="Logo" />

# Warung Nasi Elan Putra — Data Warehouse & BI Pipeline

An end-to-end pipeline from raw CSV to a Python ETL with audit quarantine, a PostgreSQL Star Schema, and a Power BI dashboard.

![Python](https://img.shields.io/badge/Python-3.x-3776AB?logo=python&logoColor=white)
![Pandas](https://img.shields.io/badge/Pandas-150458?logo=pandas&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?logo=postgresql&logoColor=white)
![Jupyter](https://img.shields.io/badge/Jupyter-F37626?logo=jupyter&logoColor=white)
![Power BI](https://img.shields.io/badge/Power%20BI-F2C811?logo=powerbi&logoColor=black)

</div>

---

## Overview

This project is a **Data Warehouse** course case study for **Warung Nasi Elan Putra**, a small Indonesian eatery. The raw transaction data (506 rows, 14 columns, January–October 2026) contains several anomalies: duplicate IDs, invalid calendar dates, negative quantities, text in price columns, inconsistent subtotals, and empty mandatory fields.

Data flow:

```text
penjualan_warung_raw.csv ─► EDA (01) ─► ETL + Audit Quarantine (02) ─► PostgreSQL: warung_clean
                                                                          │
                                         Power BI ◄─ Star Schema (03_buat_star_schema.sql)
```

- **Python ETL** cleans and standardizes the data. Problematic rows are never dropped silently; they are quarantined in `hasil_etl/audit_ditolak.csv` with an extra `alasan_ditolak` (rejection reason) column.
- **PostgreSQL** holds the `warung_clean` staging table, and plain SQL then builds the **Star Schema** (1 fact table + 4 dimensions).
- **Power BI** delivers an interactive dashboard on top of the Star Schema.

## Dashboard Preview

<table width="100%">
  <tr>
    <td width="50%" align="center"><img src="https://github.com/user-attachments/assets/9f71dc15-2c65-49b3-8849-2d3052f0814d" alt="Overview Penjualan" /></td>
    <td width="50%" align="center"><img src="https://github.com/user-attachments/assets/d79ff025-d750-4cce-a7eb-edb1455cbd19" alt="Analisis Pelanggan dan Kasbon" /></td>
  </tr>
  <tr>
    <td align="center"><b>Page 1 — Sales Overview</b><br/>Key KPIs, monthly revenue trend, revenue by project, by menu item, and payment status breakdown.</td>
    <td align="center"><b>Page 2 — Customer & Kasbon Analysis</b><br/>Kasbon (credit) receivables by customer and by foreman, revenue by transaction type, and a transaction detail table.</td>
  </tr>
</table>

## Key Features & Pipeline Highlights

- **EDA** (`01_eda_warung.ipynb`): profiling of dimensions, data types, empty values, categorical distributions, and identification of every anomaly pattern before cleansing.
- **ETL** (`02_etl_warung_postgresql.ipynb`): text standardization (trim, uppercase IDs, Title Case), imputation of non-critical attributes (`Non-Proyek`, `Proyek Umum`, `Tanpa Mandor`), and ordered business validation (completeness, calendar, numeric, then deduplication).
- **Audit quarantine:** **500 valid rows** vs **6 rejected rows**, enforced by `assert 506 == 500 + 6`.
- **Separation of concerns:** Python stops at the `warung_clean` staging table; all dimensions and the fact table are built with a separate SQL script.
- **Star Schema:** `GENERATED ALWAYS AS IDENTITY` surrogate keys, `date_key` in `YYYYMMDD` format, and reconciliation queries comparing row counts and `SUM(subtotal)` between staging and fact.
- **DAX measures (Rupiah):** Total Revenue **Rp 8.744M**, **500** Transactions, Total Kasbon Receivables **Rp 2.765M**.
- **Interactive filters:** the `asal_proyek` slicer (Page 1) and `nama_mandor` slicer (Page 2) filter all visuals on their respective pages.

## Business Insights & Key Findings

- **Revenue & Payment Composition:** Out of **500 valid transactions** (January–October 2026), total revenue reached **Rp 8.744M**, with **Kasbon (credit)** accounting for **31.62% (Rp 2.765M)**—making it the largest payment method ahead of Lunas (27.23%), Tunai (20.73%), and QRIS (20.41%).
- **Top Menu & Project Drivers:** **Ayam Goreng** is the highest-grossing menu item (generating over **Rp 3.0M**), while **Proyek Ruko Sentosa** and **Proyek Jalan Tol** drive the majority of project-based catering and meal orders.
- **Credit Risk Concentration:** Kasbon receivables are heavily concentrated under **Mandor Ujang** (exceeding **Rp 1.1M**) and frequent individual buyers such as **Maman** and **Agus**, providing clear visibility for weekly debt collection.
- **Data Integrity Protection:** Isolating **6 anomalous records** into `audit_ditolak.csv` prevented duplicate IDs, negative quantities, and invalid dates from distorting financial KPIs in the reporting layer.

## Star Schema & Data Summary

| Table | Type | Grain | Key Columns | Role |
| :--- | :--- | :--- | :--- | :--- |
| `fact_penjualan` | Fact | 1 row per transaction (500 rows) | `sales_key` (PK), `id_transaksi`, `date_key`, `menu_key`, `pelanggan_key`, `proyek_key` (FK) | Stores the `qty` and `subtotal` measures plus the `status`, `jenis_transaksi`, and `is_bawa_proyek` attributes |
| `dim_waktu` | Dimension | 1 row per transaction date | `date_key` (`YYYYMMDD`), `tanggal`, `bulan`, `nama_bulan`, `tahun` | Time-series trend analysis |
| `dim_menu` | Dimension | 1 row per menu item | `menu_key`, `nama_menu`, `kategori`, `harga_satuan` | Product performance, food vs. beverage |
| `dim_pelanggan` | Dimension | 1 row per worker/customer | `pelanggan_key`, `nama_pekerja`, `is_mandor` | Customer analysis and kasbon receivables |
| `dim_proyek` | Dimension | 1 row per project–foreman pair | `proyek_key`, `asal_proyek`, `nama_mandor` | Revenue contribution by project and foreman |

Dimension-to-fact relationships are One-to-Many (`1:*`) with Single cross-filter direction. See [`context/SCHEMA.md`](context/SCHEMA.md) for full details.

## Tech Stack & Project Structure

**Tech stack:** Python, Pandas, SQLAlchemy + psycopg2, python-dotenv, Jupyter Notebook, PostgreSQL (via Laragon), SQL, Power BI Desktop (DAX).

```text
elan-putra-dwh-pipeline/
├── CLAUDE.md
├── README.md
├── .gitignore
├── context/
│   ├── PRD.md
│   └── SCHEMA.md
├── data_raw/
│   └── penjualan_warung_raw.csv          # raw source (read-only)
├── notebooks/
│   ├── 01_eda_warung.ipynb
│   └── 02_etl_warung_postgresql.ipynb
├── hasil_etl/
│   ├── warung_clean.csv                  # 500 rows
│   └── audit_ditolak.csv                 # 6 rows
├── sql/
│   └── 03_buat_star_schema.sql
└── powerbi/
    └── dashboard_penjualan_elan_putra.pbix
```

## Local Setup & Execution Guide

**Prerequisites:** Python 3, PostgreSQL on port 5432 (Laragon), Power BI Desktop (Windows).

1. **Clone the repository:**
   ```bash
   git clone https://github.com/pnjikrniaakbr/elan-putra-dwh-pipeline.git
   cd elan-putra-dwh-pipeline
   ```
2. **Install dependencies:**
   ```bash
   pip install pandas sqlalchemy psycopg2-binary python-dotenv jupyter
   ```
3. **Set up the PostgreSQL database:** start PostgreSQL in Laragon, then create the database:
   ```sql
   CREATE DATABASE dwh_warung_elan_putra;
   ```
   Credentials are read via `os.getenv()` with an optional `.env` file. Defaults: `PG_HOST=localhost`, `PG_PORT=5432`, `PG_DATABASE=dwh_warung_elan_putra`, `PG_USER=Panji`, `PG_PASSWORD=` (empty).
4. **Run the notebooks** in order:
   ```bash
   jupyter nbconvert --to notebook --execute --inplace notebooks/01_eda_warung.ipynb
   jupyter nbconvert --to notebook --execute --inplace notebooks/02_etl_warung_postgresql.ipynb
   ```
   Output: `hasil_etl/warung_clean.csv`, `hasil_etl/audit_ditolak.csv`, and the `warung_clean` table in PostgreSQL.
5. **Build the Star Schema:**
   ```bash
   psql -h localhost -p 5432 -U Panji -d dwh_warung_elan_putra -f sql/03_buat_star_schema.sql
   ```
   The script ends with reconciliation queries (500 rows and `SUM(subtotal)` must match `warung_clean`).
6. **Open the dashboard:** open `powerbi/dashboard_penjualan_elan_putra.pbix` in Power BI Desktop. If prompted, point the data source to `localhost:5432` / `dwh_warung_elan_putra`, then **Refresh**.

## License

Developed for academic research and Data Warehouse case studies. All rights reserved © 2026 Warung Nasi Elan Putra DWH Pipeline.
