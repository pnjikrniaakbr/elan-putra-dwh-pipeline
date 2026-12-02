# Database Schema Specification — `dwh_warung_elan_putra`

## 1. Konfigurasi Koneksi & Arsitektur Gudang Data
- **DBMS:** PostgreSQL (berjalan lokal melalui Laragon).
- **Parameter Koneksi:**
  - `Host`: `localhost`
  - `Port`: `5432`
  - `Database`: `dwh_warung_elan_putra`
  - `Schema`: `public`
  - `User`: `Panji`
- **Arsitektur Penyimpanan:** Pemisahan dua lapisan utama:
  1. **Lapisan Staging (`warung_clean`):** Tabel datar (*flat table*) hasil pembersihan Python ETL.
  2. **Lapisan Dimensional (*Star Schema*):** Terdiri atas 1 tabel fakta (`fact_penjualan`) di pusat yang dikelilingi 4 tabel dimensi (`dim_waktu`, `dim_menu`, `dim_pelanggan`, `dim_proyek`).

```text
                    +-------------------+
                    |    dim_waktu      |
                    |-------------------|
                    | PK date_key (INT) |
                    |    tanggal        |
                    |    hari, bulan    |
                    |    nama_bulan     |
                    |    tahun          |
                    +---------+---------+
                              | 1
                              |
                              | *
+-------------------+  1    * +-------------------+ *    1  +--------------------+
|    dim_menu       +---------+  fact_penjualan   +---------+   dim_pelanggan    |
|-------------------|         |-------------------|         |--------------------|
| PK menu_key (INT) |         | PK sales_key      |         | PK pelanggan_key   |
|    nama_menu (UQ) |         |    id_transaksi   |         |    nama_pekerja(UQ)|
|    kategori       |         | FK date_key       |         |    is_mandor       |
|    harga_satuan   |         | FK menu_key       |         +--------------------+
+-------------------+         | FK pelanggan_key  |
                              | FK proyek_key     |
                              |    is_bawa_proyek |
                              |    jenis_transaksi|
                              |    status         |
                              |    qty            |
                              |    subtotal       |
                              +---------+---------+
                                        | *
                                        |
                                        | 1
                              +---------+---------+
                              |    dim_proyek     |
                              |-------------------|
                              | PK proyek_key     |
                              |    asal_proyek    |
                              |    nama_mandor    |
                              | UQ (proyek,mandor)|
                              +-------------------+
```

---

## 2. Spesifikasi Lapisan Berkas (*File Storage Layer*)

### A. Sumber Mentah: `data_raw/penjualan_warung_raw.csv` (*Read-Only*)
- **Delimiter:** Titik koma (`;`) | **Encoding:** `utf-8-sig` | **Volume:** 506 baris, 14 kolom.
- **Kolom Sumber:** `id_transaksi`, `tgl_transaksi`, `nama_pekerja`, `is_mandor`, `asal_proyek`, `nama_mandor`, `nama_menu`, `kategori`, `is_bawa_proyek`, `qty`, `harga_satuan`, `subtotal`, `jenis_transaksi`, `status`.

### B. Keluaran Bersih: `hasil_etl/warung_clean.csv`
- **Delimiter:** Koma (`,`) | **Encoding:** `utf-8-sig` | **Volume Target:** 500 baris, 15 kolom (14 kolom standar + `tgl_proses`).

### C. Karantina Audit: `hasil_etl/audit_ditolak.csv`
- **Delimiter:** Koma (`,`) | **Encoding:** `utf-8-sig` | **Volume Target:** 6 baris, 15 kolom (14 kolom mentah + `alasan_ditolak`).

---

## 3. Lapisan Staging: Tabel `warung_clean`
Dibuat dan diisi langsung oleh skrip Python (`notebooks/02_etl_warung_postgresql.ipynb`) menggunakan metode `df_clean.to_sql(name="warung_clean", con=engine, if_exists="replace", index=False, dtype=...)`.

| No | Nama Kolom | Tipe PostgreSQL | Tipe SQLAlchemy | Keterangan & Aturan Transformasi |
| :- | :--- | :--- | :--- | :--- |
| 1 | `id_transaksi` | `VARCHAR(20)` | `String(20)` | Kode transaksi unik huruf kapital (`TRX-0001` s.d. `TRX-0500`). |
| 2 | `tgl_transaksi` | `DATE` | `Date()` | Tanggal transaksi valid hasil konversi dari `DD/MM/YYYY`. |
| 3 | `nama_pekerja` | `VARCHAR(100)` | `String(100)` | Nama pembeli dalam format *Title Case*. |
| 4 | `is_mandor` | `INTEGER` | `Integer()` | Penanda status pembeli (`0` = pekerja, `1` = mandor). |
| 5 | `asal_proyek` | `VARCHAR(100)` | `String(100)` | Lokasi proyek (*Title Case*; kosong $\rightarrow$ `"Non-Proyek"`, `"Proyek"` $\rightarrow$ `"Proyek Umum"`). |
| 6 | `nama_mandor` | `VARCHAR(100)` | `String(100)` | Nama mandor (*Title Case*; kosong $\rightarrow$ `"Tanpa Mandor"`). |
| 7 | `nama_menu` | `VARCHAR(100)` | `String(100)` | Nama menu dalam format *Title Case* (6 menu unik). |
| 8 | `kategori` | `VARCHAR(50)` | `String(50)` | Kategori menu (`Makanan` atau `Minuman`). |
| 9 | `is_bawa_proyek` | `INTEGER` | `Integer()` | Penanda pesanan dibawa ke proyek (`1` = ya, `0` = tidak). |
| 10 | `qty` | `INTEGER` | `Integer()` | Jumlah porsi terjual ($> 0$). |
| 11 | `harga_satuan` | `NUMERIC(12,2)` | `Numeric(12, 2)` | Harga per porsi dalam Rupiah ($> 0$). |
| 12 | `subtotal` | `NUMERIC(14,2)` | `Numeric(14, 2)` | Nilai transaksi (`qty * harga_satuan`). |
| 13 | `jenis_transaksi` | `VARCHAR(30)` | `String(30)` | Jenis layanan (`Harian` atau `Catering`). |
| 14 | `status` | `VARCHAR(30)` | `String(30)` | Status pembayaran baku (`Tunai`, `Lunas`, `Kasbon`, `QRIS`). |
| 15 | `tgl_proses` | `DATE` | `Date()` | Metadata tanggal eksekusi ETL (`Asia/Jakarta`). |

---

## 4. Lapisan Dimensional: Star Schema (`sql/03_buat_star_schema.sql`)
Seluruh tabel di bawah ini dibuat ulang (*full rebuild*) menggunakan SQL murni dari sumber `warung_clean`.

### 4.1. Tabel Dimensi Waktu: `dim_waktu`
- **Grain:** Satu baris untuk setiap tanggal unik terjadinya transaksi.
- **Aturan Populasi:** Diekstrak menggunakan `SELECT DISTINCT` dari `warung_clean.tgl_transaksi`.

| Nama Kolom | Tipe Data SQL | Constraint | Deskripsi |
| :--- | :--- | :--- | :--- |
| `date_key` | `INTEGER` | `PRIMARY KEY` | *Smart key* berformat `YYYYMMDD` (contoh: `20260311`). |
| `tanggal` | `DATE` | `NOT NULL UNIQUE` | Tanggal kalender standar (`YYYY-MM-DD`). |
| `hari` | `INTEGER` | `NOT NULL` | Nomor tanggal dalam bulan ($1$–$31$). |
| `bulan` | `INTEGER` | `NOT NULL` | Nomor urut bulan ($1$–$12$), dipakai untuk pengurutan grafik Power BI. |
| `nama_bulan` | `VARCHAR(15)` | `NOT NULL` | Nama bulan tanpa spasi tambahan (`TO_CHAR(tanggal, 'FMMonth')`). |
| `tahun` | `INTEGER` | `NOT NULL` | Tahun transaksi (`2026`). |

### 4.2. Tabel Dimensi Produk/Menu: `dim_menu`
- **Grain:** Satu baris untuk setiap menu unik.
- **Aturan Populasi:** `SELECT DISTINCT ON (nama_menu)` dari `warung_clean`.

| Nama Kolom | Tipe Data SQL | Constraint | Deskripsi |
| :--- | :--- | :--- | :--- |
| `menu_key` | `INTEGER` | `GENERATED ALWAYS AS IDENTITY PRIMARY KEY` | *Surrogate key* dimensi menu. |
| `nama_menu` | `VARCHAR(100)` | `NOT NULL UNIQUE` | *Natural key* nama menu (`Ayam Goreng`, `Es Teh`, dll.). |
| `kategori` | `VARCHAR(50)` | `NOT NULL` | Kelompok menu (`Makanan` / `Minuman`). |
| `harga_satuan` | `NUMERIC(12,2)` | `NOT NULL` | Harga satuan standar per porsi. |

### 4.3. Tabel Dimensi Pelanggan: `dim_pelanggan`
- **Grain:** Satu baris untuk setiap pekerja/pembeli unik.
- **Aturan Populasi:** `SELECT DISTINCT ON (nama_pekerja)` dari `warung_clean`.

| Nama Kolom | Tipe Data SQL | Constraint | Deskripsi |
| :--- | :--- | :--- | :--- |
| `pelanggan_key` | `INTEGER` | `GENERATED ALWAYS AS IDENTITY PRIMARY KEY` | *Surrogate key* dimensi pelanggan. |
| `nama_pekerja` | `VARCHAR(100)` | `NOT NULL UNIQUE` | *Natural key* nama pekerja pembeli. |
| `is_mandor` | `INTEGER` | `NOT NULL` | Status jabatan pembeli (`0` = pekerja, `1` = mandor). |

### 4.4. Tabel Dimensi Proyek: `dim_proyek`
- **Grain:** Satu baris untuk setiap kombinasi unik pasangan lokasi proyek dan mandor penanggung jawab.
- **Aturan Populasi:** `SELECT DISTINCT asal_proyek, nama_mandor` dari `warung_clean`.
- **Catatan Teknis Join:** Karena satu nama proyek dapat muncul baik dengan nama mandor spesifik maupun `"Tanpa Mandor"`, pengisian `fact_penjualan` **wajib** mencocokkan kedua kolom (`pr.asal_proyek = s.asal_proyek AND pr.nama_mandor = s.nama_mandor`) agar tidak terjadi penggandaan baris (*fan-out*).

| Nama Kolom | Tipe Data SQL | Constraint | Deskripsi |
| :--- | :--- | :--- | :--- |
| `proyek_key` | `INTEGER` | `GENERATED ALWAYS AS IDENTITY PRIMARY KEY` | *Surrogate key* dimensi proyek. |
| `asal_proyek` | `VARCHAR(100)` | `NOT NULL` | Nama lokasi proyek atau `"Non-Proyek"` / `"Proyek Umum"`. |
| `nama_mandor` | `VARCHAR(100)` | `NOT NULL` | Nama mandor proyek atau `"Tanpa Mandor"`. |
| — | — | `CONSTRAINT uq_proyek_mandor UNIQUE (asal_proyek, nama_mandor)` | Menjamin keunikan kombinasi proyek dan mandor. |

### 4.5. Tabel Fakta Penjualan: `fact_penjualan`
- **Grain:** Satu baris merepresentasikan satu transaksi penjualan (`id_transaksi`) yang tercatat di Warung Nasi Elan Putra (**500 baris**).
- **Aturan Populasi:** `INNER JOIN` antara `warung_clean` dengan keempat tabel dimensi untuk mengganti *natural key* menjadi *surrogate key*.

| Nama Kolom | Tipe Data SQL | Constraint / Relasi | Deskripsi |
| :--- | :--- | :--- | :--- |
| `sales_key` | `BIGINT` | `GENERATED ALWAYS AS IDENTITY PRIMARY KEY` | *Surrogate key* utama tabel fakta. |
| `id_transaksi` | `VARCHAR(20)` | `NOT NULL UNIQUE` | *Degenerate dimension* kode transaksi operasional (`TRX-XXXX`). |
| `date_key` | `INTEGER` | `NOT NULL REFERENCES dim_waktu(date_key)` | *Foreign key* ke dimensi waktu. |
| `menu_key` | `INTEGER` | `NOT NULL REFERENCES dim_menu(menu_key)` | *Foreign key* ke dimensi menu. |
| `pelanggan_key` | `INTEGER` | `NOT NULL REFERENCES dim_pelanggan(pelanggan_key)` | *Foreign key* ke dimensi pelanggan. |
| `proyek_key` | `INTEGER` | `NOT NULL REFERENCES dim_proyek(proyek_key)` | *Foreign key* ke dimensi proyek. |
| `is_bawa_proyek` | `INTEGER` | `NOT NULL` | Atribut transaksi dibawa ke proyek (`1` / `0`). |
| `jenis_transaksi` | `VARCHAR(30)` | `NOT NULL` | Atribut tipe layanan (`Harian` / `Catering`). |
| `status` | `VARCHAR(30)` | `NOT NULL` | Atribut status pembayaran (`Tunai`, `Lunas`, `Kasbon`, `QRIS`). |
| `qty` | `INTEGER` | `NOT NULL CHECK (qty > 0)` | *Measure* kuantitas porsi terjual. |
| `subtotal` | `NUMERIC(14,2)` | `NOT NULL` | *Measure* total nilai penjualan dalam Rupiah. |

---

## 5. Aturan Integritas Eksekusi & Rekonsiliasi SQL
1. **Urutan Penghapusan Tabel (*Rebuild Order*):**
   ```sql
   DROP TABLE IF EXISTS fact_penjualan;
   DROP TABLE IF EXISTS dim_proyek;
   DROP TABLE IF EXISTS dim_pelanggan;
   DROP TABLE IF EXISTS dim_menu;
   DROP TABLE IF EXISTS dim_waktu;
   ```
2. **Kueri Rekonsiliasi Wajib:**
   Skrip SQL harus diakhiri dengan pengecekan kesetaraan antara tabel *staging* dan tabel fakta:
   - `COUNT(*)` pada `warung_clean` ($= 500$) harus sama persis dengan `COUNT(*)` pada `fact_penjualan` ($= 500$).
   - `SUM(subtotal)` pada `warung_clean` harus sama persis dengan `SUM(subtotal)` pada `fact_penjualan`.
3. **Konfigurasi Relasi Power BI:**
   - Seluruh hubungan antara tabel dimensi dan `fact_penjualan` diatur dengan kardinalitas **One-to-Many (`1:*`)** dan **Cross-filter direction: Single** (dari dimensi ke fakta).