# CLAUDE.md — Engineering Rules & Project Context (`elan-putra-dwh-pipeline`)

## 1. Gambaran Umum Proyek
Proyek ini adalah implementasi pipeline **Data Engineering & Business Intelligence (End-to-End)** untuk studi kasus **Warung Nasi Elan Putra** dalam mata kuliah **Data Warehouse**.

Alur data utama:
`data_raw/penjualan_warung_raw.csv` $\rightarrow$ **Python EDA & ETL (`01_eda_warung.ipynb`, `02_etl_warung_postgresql.ipynb`)** $\rightarrow$ **PostgreSQL Staging (`warung_clean`) & Audit CSV (`audit_ditolak.csv`)** $\rightarrow$ **SQL Star Schema (`03_buat_star_schema.sql`)** $\rightarrow$ **Power BI Desktop Dashboard**.

---

## 2. Protokol Multi-Model Agent (Plan Mode $\rightarrow$ Bypass Mode)
1. **Tahap Perencanaan (Plan Mode — Claude Opus 5.5):**
   - Baca dokumen ini (`CLAUDE.md`), `context/PRD.md`, dan `context/SCHEMA.md` secara menyeluruh.
   - Lakukan inspeksi langsung terhadap `data_raw/penjualan_warung_raw.csv` untuk memverifikasi jumlah baris, pemisah kolom, dan seluruh pola anomali sebelum menyusun rencana kerja.
2. **Tahap Eksekusi (Bypass Mode — Claude Sonnet 5.5 / Gemini Hydrogen 4 High):**
   - Bangun struktur folder standar industri secara otomatis dan rapi.
   - Tulis seluruh skrip Python dan SQL sesuai batasan arsitektur di bawah.
   - **Wajib mengeksekusi** kedua file Jupyter Notebook hingga tuntas (`jupyter nbconvert --to notebook --execute --inplace ...`) sehingga hasil keluaran (*cell outputs*) tersimpan di dalam file `.ipynb` untuk penilaian dosen di GitHub.
   - Verifikasi keberhasilan koneksi dan kesesuaian jumlah baris di database PostgreSQL lokal.

---

## 3. Standar Struktur Direktori Repositori
Buat dan pertahankan struktur direktori berikut agar rapi sesuai standar industri *Data Engineering*:

```text
elan-putra-dwh-pipeline/
├── CLAUDE.md                                 # Instruksi utama & aturan teknis proyek
├── .gitignore                                # Abaikan .env, __pycache__, .ipynb_checkpoints
├── context/
│   ├── PRD.md                                # Spesifikasi kebutuhan & aturan cleansing
│   └── SCHEMA.md                             # Dokumentasi skema staging & Star Schema
├── data_raw/
│   └── penjualan_warung_raw.csv              # Sumber data mentah (IMMUTABLE / READ-ONLY)
├── notebooks/
│   ├── 01_eda_warung.ipynb                   # Exploratory Data Analysis & profil anomali
│   └── 02_etl_warung_postgresql.ipynb        # Pipeline ETL, karantina audit, & load PostgreSQL
├── hasil_etl/
│   ├── warung_clean.csv                      # Salinan CSV hasil pembersihan (500 baris)
│   └── audit_ditolak.csv                     # File karantina data tidak valid & duplikat (6 baris)
├── sql/
│   └── 03_buat_star_schema.sql               # DDL & DML pembentukan Dimensi + Tabel Fakta
└── powerbi/
    └── .gitkeep                              # Direktori penyimpanan file .pbix Power BI
```

> **Catatan tentang `README.md`:** Jangan membuat atau menimpa `README.md` pada tahap awal ini kecuali diminta secara eksplisit oleh pengguna, karena file `README.md` akan diinisialisasi terlebih dahulu melalui GitHub sebelum dirapikan di tahap akhir.

---

## 4. Batasan Arsitektur & Aturan Wajib (Strict Guardrails)

### A. Immutability Data Mentah
- **Dilarang keras** mengubah, memodifikasi, menimpa, atau menghapus file apa pun di dalam direktori `data_raw/`. Semua pembacaan dari `data_raw/penjualan_warung_raw.csv` bersifat *read-only*.

### B. Pemisahan Tanggung Jawab (*Separation of Concerns*)
- **Python (`02_etl_warung_postgresql.ipynb`)** hanya bertanggung jawab sampai menghasilkan:
  1. File `hasil_etl/warung_clean.csv` dan `hasil_etl/audit_ditolak.csv`.
  2. Tabel *flat staging* bernama **`warung_clean`** di PostgreSQL (`if_exists="replace"`).
- **SQL (`sql/03_buat_star_schema.sql`)** wajib ditulis dalam file SQL terpisah untuk memecah `warung_clean` menjadi model dimensional (**Star Schema**):
  - Tabel Dimensi: `dim_waktu`, `dim_menu`, `dim_pelanggan`, `dim_proyek`.
  - Tabel Fakta: `fact_penjualan`.
- Jangan membuat tabel dimensi atau tabel fakta dari dalam kode Python.

### C. Konfigurasi Database & Lingkungan Windows (Laragon)
- **Server PostgreSQL:** Berjalan lokal melalui Laragon pada `host = "localhost"`, `port = 5432`, `database = "dwh_warung_elan_putra"`, `user = "Panji"`.
- **Manajemen Kredensial:** Gunakan `os.getenv()` dengan dukungan `.env` (jika ada) dan nilai default lokal (`PG_HOST="localhost"`, `PG_PORT=5432`, `PG_DATABASE="dwh_warung_elan_putra"`, `PG_USER="Panji"`, `PG_PASSWORD=""`). Jangan menulis *password* sensitif secara *hardcoded* yang berisiko terunggah ke GitHub.
- **Kompatibilitas Windows:** Tetapkan `os.environ["DISABLE_SQLALCHEMY_CEXT"] = "1"` sebelum mengimpor `sqlalchemy` guna mencegah galat ekstensi biner C (`_collections_cy`) pada Python di Windows.

---

## 5. Aturan Pembersihan Data & Karantina Audit
1. **Pembacaan Mentah Presisi:**
   - Baca `data_raw/penjualan_warung_raw.csv` (506 baris, 14 kolom) dengan `sep=";"`, `dtype="string"`, `keep_default_na=False`, dan `encoding="utf-8-sig"`.
2. **Standardisasi & Imputasi Atribut Non-Kritis:**
   - Hapus spasi liar di awal/akhir teks (`.str.strip()`) pada seluruh kolom.
   - `id_transaksi`: Ubah ke huruf kapital (`.str.upper()`, format `TRX-XXXX`).
   - `status`: Seragamkan kapitalisasi menjadi `Tunai`, `Lunas`, `Kasbon`, dan `QRIS`.
   - `jenis_transaksi`, `nama_menu`, `kategori`, `nama_pekerja`: Seragamkan ke format *Title Case*.
   - `asal_proyek`: Jika kosong (`""`) isi dengan `"Non-Proyek"`; jika hanya tertulis `"Proyek"` ubah menjadi `"Proyek Umum"`.
   - `nama_mandor`: Jika kosong (`""`) isi dengan `"Tanpa Mandor"`.
3. **Validasi & Karantina Audit (`hasil_etl/audit_ditolak.csv`):**
   - Jangan menghapus baris bermasalah secara diam-diam. Setiap baris yang ditolak wajib disimpan ke `hasil_etl/audit_ditolak.csv` dengan kolom tambahan **`alasan_ditolak`**.
   - Kriteria penolakan:
     - Kolom identitas/transaksi wajib (`id_transaksi`, `tgl_transaksi`, `nama_pekerja`, `nama_menu`, `kategori`, `jenis_transaksi`, `status`) kosong (contoh: `TRX-0504`).
     - `tgl_transaksi` tidak valid pada kalender saat di-*parse* dengan format `%d/%m/%Y` (contoh: `31/02/2026` pada `TRX-0501`).
     - `qty`, `harga_satuan`, atau `subtotal` bukan angka valid, bernilai $\le 0$, atau tidak memenuhi persamaan `qty * harga_satuan == subtotal` (contoh: `TRX-0502`, `TRX-0503`, `TRX-0505`).
   - **Urutan Deduplikasi:** Saring baris cacat di atas **terlebih dahulu**, baru kemudian deteksi duplikat `id_transaksi` pada kandidat data valid dengan mempertahankan kemunculan pertama (`keep="first"`), lalu kirimkan baris duplikatnya ke `hasil_etl/audit_ditolak.csv` (contoh: duplikat `TRX-0001`).
   - **Asersi Wajib:** `assert len(df_raw) == len(df_clean) + len(df_reject)` (`506 == 500 + 6`).

---

## 6. Spesifikasi Star Schema (`sql/03_buat_star_schema.sql`)
- Seluruh pembuatan tabel menggunakan sintaks PostgreSQL modern (`GENERATED ALWAYS AS IDENTITY` untuk *surrogate key* pada `dim_menu`, `dim_pelanggan`, `dim_proyek`, dan `fact_penjualan`; serta `INTEGER` format `YYYYMMDD` untuk `dim_waktu.date_key`).
- Penghapusan tabel saat *rebuild* wajib mendahulukan `DROP TABLE IF EXISTS fact_penjualan;` sebelum tabel dimensi karena batasan *Foreign Key*.
- Bagian akhir skrip SQL wajib menyertakan:
  1. Kueri rekonsiliasi yang membandingkan jumlah baris (`500`) dan `SUM(subtotal)` antara `warung_clean` dan `fact_penjualan`.
  2. Contoh kueri analitik BI siap pakai (omzet per menu/kategori, tren omzet bulanan, distribusi status pembayaran, dan kontribusi asal proyek).

---

## 7. Standar Kualitas Kode & Dokumentasi
- Seluruh sel Markdown dalam notebook (`.ipynb`) dan komentar dalam SQL (`.sql`) ditulis dalam **Bahasa Indonesia yang baku, jelas, dan akademis** agar mudah dipresentasikan saat evaluasi UAS.
- Gunakan `assert` di akhir pipeline Python untuk memastikan keunikan `id_transaksi`, ketiadaan nilai `NULL` pada kolom kunci, dan kesesuaian jumlah baris antara DataFrame bersih dan tabel PostgreSQL `warung_clean`.