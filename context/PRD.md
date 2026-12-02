# Product Requirements Document (PRD) — Data Warehouse & BI Warung Nasi Elan Putra

## 1. Latar Belakang & Tujuan Proyek
Proyek ini bertujuan merancang dan mengimplementasikan arsitektur **Data Warehouse (Star Schema)** serta alur pemrosesan **ETL (*Extract, Transform, Load*)** untuk studi kasus operasional **Warung Nasi Elan Putra** dalam mata kuliah **Data Warehouse**.

Hasil akhir proyek berupa gudang data relasional di **PostgreSQL** yang bersih, teraudit, dan terstruktur dalam skema dimensional sehingga siap dihubungkan ke **Microsoft Power BI Desktop** untuk menyajikan dasbor analitik penjualan yang interaktif dan akurat.

---

## 2. Spesifikasi Sumber Data (*Raw Data Layer*)
- **Lokasi Berkas:** `data_raw/penjualan_warung_raw.csv` (bersifat *read-only* / tidak boleh diubah).
- **Format Teknis:** CSV dengan pemisah titik koma (`sep=";"`), pengodean `utf-8-sig`.
- **Dimensi Dataset:** **506 baris** catatan transaksi mentah (rentang tanggal valid: 2 Januari 2026 – 29 Oktober 2026) dan **14 kolom**:
  1. `id_transaksi` — Kode unik transaksi (`TRX-0001` s.d. `TRX-0505`, dengan 1 duplikat).
  2. `tgl_transaksi` — Tanggal terjadinya transaksi (format target `DD/MM/YYYY`).
  3. `nama_pekerja` — Nama pelanggan/pekerja yang melakukan pembelian.
  4. `is_mandor` — Penanda status pembeli (`0` = pekerja biasa, `1` = mandor).
  5. `asal_proyek` — Lokasi/nama proyek tempat pekerja bertugas.
  6. `nama_mandor` — Nama mandor penanggung jawab proyek.
  7. `nama_menu` — Nama item makanan atau minuman yang dipesan.
  8. `kategori` — Kelompok menu (`Makanan` atau `Minuman`).
  9. `is_bawa_proyek` — Penanda pesanan dibawa ke lokasi proyek (`1` = ya, `0` = makan di tempat/non-proyek).
  10. `qty` — Jumlah porsi yang dibeli.
  11. `harga_satuan` — Harga per porsi dalam Rupiah.
  12. `subtotal` — Total nilai pembayaran item dalam Rupiah.
  13. `jenis_transaksi` — Tipe layanan pemesanan (`harian` atau `catering`).
  14. `status` — Status/metode pembayaran (`Tunai`, `Lunas`, `Kasbon`, `QRIS`).

---

## 3. Kebutuhan Fungsional & Aturan Pemrosesan Data

### FR-01: Eksplorasi & Profiling Data Mentah (`notebooks/01_eda_warung.ipynb`)
Notebook EDA wajib menyajikan analisis komprehensif sebelum pembersihan dilakukan, meliputi:
- Pemeriksaan dimensi baris dan kolom, tipe data awal, serta jumlah nilai kosong (*empty string* / `NULL`) per kolom.
- Distribusi nilai unik untuk kolom kategorikal (`status`, `jenis_transaksi`, `kategori`, `nama_menu`, `asal_proyek`, `nama_mandor`).
- Identifikasi eksplisit seluruh anomali data kotor (duplikasi ID, tanggal tidak valid pada kalender, kuantitas negatif, teks pada kolom harga, selisih perkalian `subtotal`, dan kolom identitas wajib yang kosong).

### FR-02: Standardisasi & Normalisasi Teks (`notebooks/02_etl_warung_postgresql.ipynb`)
Seluruh kolom dibaca terlebih dahulu sebagai tipe `string` agar tidak terjadi konversi otomatis yang keliru, kemudian dinormalisasi dengan aturan berikut:
- **Sanitasi Spasi:** Menghapus spasi berlebih di awal dan akhir nilai (`.str.strip()`) pada seluruh 14 kolom.
- **Kode Transaksi (`id_transaksi`):** Diseragamkan ke huruf kapital penuh (`.str.upper()`, pola `TRX-XXXX`).
- **Status Pembayaran (`status`):** Menyeragamkan seluruh variasi penulisan huruf besar-kecil menjadi 4 nilai baku kanonik: `Tunai`, `Lunas`, `Kasbon`, dan `QRIS`.
- **Atribut Nama & Kategori (`jenis_transaksi`, `nama_menu`, `kategori`, `nama_pekerja`):** Diseragamkan menggunakan format *Title Case* (`.str.title()`).

### FR-03: Imputasi Nilai Kosong pada Atribut Non-Kritis
Nilai kosong pada atribut pelengkap dimensi proyek tidak boleh menyebabkan transaksi ditolak, melainkan diisi dengan nilai default yang informatif:
- **`asal_proyek`:**
  - Nilai kosong (`""`) diubah menjadi `"Non-Proyek"` (teridentifikasi 16 baris).
  - Nilai tidak spesifik yang hanya tertulis `"Proyek"` diubah menjadi `"Proyek Umum"` (teridentifikasi 10 baris).
- **`nama_mandor`:**
  - Nilai kosong (`""`) diubah menjadi `"Tanpa Mandor"` (teridentifikasi 42 baris).

### FR-04: Validasi Aturan Bisnis & Karantina Audit (`hasil_etl/audit_ditolak.csv`)
Baris yang melanggar integritas data tidak boleh dihapus secara diam-diam, melainkan dipisahkan ke berkas karantina **`hasil_etl/audit_ditolak.csv`** dengan tambahan kolom **`alasan_ditolak`**.

Urutan evaluasi wajib dijalankan dalam dua tahap (penyaringan data cacat terlebih dahulu, baru penghapusan duplikat agar baris cacat tidak mengalahkan baris valid):
1. **Kelengkapan Identitas Wajib:** Tolak baris jika salah satu kolom `id_transaksi`, `tgl_transaksi`, `nama_pekerja`, `nama_menu`, `kategori`, `jenis_transaksi`, atau `status` bernilai kosong (menangkap `TRX-0504` dengan `nama_pekerja` kosong).
2. **Validitas Kalender:** Tolak baris jika `tgl_transaksi` gagal dikonversi dengan format `%d/%m/%Y` (menangkap `TRX-0501` dengan tanggal tidak sah `31/02/2026`).
3. **Validitas Numerik & Konsistensi Kalkulasi:** Tolak baris jika `qty`, `harga_satuan`, atau `subtotal` bukan bilangan valid, memiliki nilai $\le 0$, atau tidak memenuhi persamaan $\text{qty} \times \text{harga\_satuan} = \text{subtotal}$ (menangkap `TRX-0502` dengan `qty = -2`, `TRX-0503` dengan `harga_satuan = 'invalid'`, dan `TRX-0505` dengan `subtotal = 99000` yang seharusnya $2 \times 5000 = 10000$).
4. **Deduplikasi Transaksi:** Dari kandidat data yang lulus aturan 1–3, pertahankan kemunculan pertama (`keep="first"`) berdasarkan `id_transaksi` dan pindahkan baris duplikatnya ke file audit (menangkap duplikat `TRX-0001` pada baris terakhir dataset).

**Target Rekonsiliasi Jumlah Baris:**
$$\text{Total Sumber (506)} = \text{Data Bersih (500)} + \text{Data Ditolak (6)}$$

### FR-05: Pemuatan Data ke Tabel Staging PostgreSQL (`warung_clean`)
- Menambahkan kolom audit **`tgl_proses`** yang mencatat tanggal eksekusi pipeline ETL pada zona waktu `Asia/Jakarta`.
- Mengekspor salinan dataset bersih ke berkas **`hasil_etl/warung_clean.csv`**.
- Memuat DataFrame bersih ke tabel **`warung_clean`** pada database PostgreSQL **`dwh_warung_elan_putra`** (port `5432`) menggunakan mode `if_exists="replace"` dengan definisi tipe kolom SQL eksplisit (`DATE`, `INTEGER`, `NUMERIC`, `VARCHAR`).

### FR-06: Pembentukan Star Schema via SQL Terpisah (`sql/03_buat_star_schema.sql`)
- Seluruh pembuatan tabel dimensi (`dim_waktu`, `dim_menu`, `dim_pelanggan`, `dim_proyek`) dan tabel fakta (`fact_penjualan`) wajib dijalankan melalui skrip SQL terpisah dari tabel sumber `warung_clean` (detail skema merujuk pada `context/SCHEMA.md`).
- Skrip wajib diakhiri dengan kueri rekonsiliasi yang membuktikan bahwa jumlah baris (`500`) dan total omzet (`SUM(subtotal)`) pada `fact_penjualan` identik dengan `warung_clean`.

---

## 4. Kebutuhan Analitik & KPI Dashboard Power BI
Model dimensional yang dihasilkan harus mampu menjawab kebutuhan analisis bisnis Warung Nasi Elan Putra melalui visualisasi Power BI berikut:

1. **Kartu Indikator Utama (*KPI Cards*):**
   - **Total Omzet:** `SUM(fact_penjualan[subtotal])`
   - **Total Porsi Terjual:** `SUM(fact_penjualan[qty])`
   - **Total Transaksi:** `COUNTROWS(fact_penjualan)`
   - **Rata-rata Nilai Transaksi:** `AVERAGE(fact_penjualan[subtotal])`
2. **Analisis Tren Waktu (*Time-Series*):** Grafik tren omzet bulanan dan harian menggunakan atribut dari `dim_waktu`.
3. **Performa Produk:** Grafik perbandingan omzet dan kuantitas porsi terjual berdasarkan `nama_menu` dan `kategori` (`Makanan` vs `Minuman`) dari `dim_menu`.
4. **Analisis Metode & Status Pembayaran:** Proporsi transaksi berdasarkan `status` (`Lunas`, `Tunai`, `QRIS`, dan pemantauan piutang `Kasbon`).
5. **Kontribusi Proyek & Mandor:** Peringkat omzet berdasarkan `asal_proyek` dan `nama_mandor` dari `dim_proyek`, disertai *Slicer* interaktif untuk `jenis_transaksi` (`Harian` vs `Catering`) dan `is_bawa_proyek`.

---

## 5. Kriteria Penerimaan (*Acceptance Criteria*)
Proyek dinyatakan selesai dan siap dikumpulkan apabila seluruh poin berikut terpenuhi:
- [ ] Folder `data_raw/penjualan_warung_raw.csv` tetap utuh tanpa perubahan apa pun.
- [ ] Kedua file notebook (`01_eda_warung.ipynb` dan `02_etl_warung_postgresql.ipynb`) telah dijalankan dari atas ke bawah tanpa error dan menyimpan output eksekusi di setiap sel.
- [ ] Berkas `hasil_etl/warung_clean.csv` memuat tepat **500 baris** bersih dan `hasil_etl/audit_ditolak.csv` memuat tepat **6 baris** ditolak beserta kolom `alasan_ditolak`.
- [ ] Database PostgreSQL `dwh_warung_elan_putra` memuat 6 tabel (`warung_clean`, `dim_waktu`, `dim_menu`, `dim_pelanggan`, `dim_proyek`, dan `fact_penjualan`) dengan total baris dan nilai omzet yang terverifikasi sama.