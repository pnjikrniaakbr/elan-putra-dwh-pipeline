-- =============================================================================
-- 03_buat_star_schema.sql
-- Pembentukan Star Schema Data Warehouse Warung Nasi Elan Putra
-- Database : dwh_warung_elan_putra (PostgreSQL)
-- Sumber   : tabel staging warung_clean (dimuat oleh 02_etl_warung_postgresql.ipynb)
--
-- Keluaran : dim_waktu, dim_menu, dim_pelanggan, dim_proyek, fact_penjualan
--
-- Cara menjalankan (skrip bersifat idempoten / dapat dijalankan berulang kali):
--   psql -h localhost -U Panji -d dwh_warung_elan_putra -v ON_ERROR_STOP=1 -f sql/03_buat_star_schema.sql
--
-- Seluruh skrip dibungkus dalam satu transaksi. Apabila salah satu langkah atau
-- pemeriksaan rekonsiliasi gagal, seluruh perubahan dibatalkan (ROLLBACK otomatis).
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Penghapusan tabel (urutan rebuild)
-- Tabel fakta wajib dihapus lebih dahulu karena memiliki Foreign Key ke dimensi.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS fact_penjualan;
DROP TABLE IF EXISTS dim_proyek;
DROP TABLE IF EXISTS dim_pelanggan;
DROP TABLE IF EXISTS dim_menu;
DROP TABLE IF EXISTS dim_waktu;

-- -----------------------------------------------------------------------------
-- 2. Definisi struktur tabel dimensi (DDL)
-- -----------------------------------------------------------------------------

-- Dimensi waktu. Grain: satu baris per tanggal transaksi unik.
-- date_key berupa smart key INTEGER berformat YYYYMMDD.
CREATE TABLE dim_waktu (
    date_key   INTEGER     PRIMARY KEY,
    tanggal    DATE        NOT NULL UNIQUE,
    hari       INTEGER     NOT NULL,
    bulan      INTEGER     NOT NULL,   -- nomor bulan, dipakai untuk pengurutan grafik Power BI
    nama_bulan VARCHAR(15) NOT NULL,
    tahun      INTEGER     NOT NULL
);

-- Dimensi menu. Grain: satu baris per menu unik.
CREATE TABLE dim_menu (
    menu_key     INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nama_menu    VARCHAR(100)  NOT NULL UNIQUE,
    kategori     VARCHAR(50)   NOT NULL,
    harga_satuan NUMERIC(12,2) NOT NULL
);

-- Dimensi pelanggan. Grain: satu baris per pekerja/pembeli unik.
CREATE TABLE dim_pelanggan (
    pelanggan_key INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nama_pekerja  VARCHAR(100) NOT NULL UNIQUE,
    is_mandor     INTEGER      NOT NULL
);

-- Dimensi proyek. Grain: satu baris per kombinasi unik (lokasi proyek, mandor).
CREATE TABLE dim_proyek (
    proyek_key   INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    asal_proyek  VARCHAR(100) NOT NULL,
    nama_mandor  VARCHAR(100) NOT NULL,
    CONSTRAINT uq_proyek_mandor UNIQUE (asal_proyek, nama_mandor)
);

-- -----------------------------------------------------------------------------
-- 3. Definisi tabel fakta (DDL)
-- Grain: satu baris per transaksi penjualan (id_transaksi).
-- -----------------------------------------------------------------------------
CREATE TABLE fact_penjualan (
    sales_key       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_transaksi    VARCHAR(20)   NOT NULL UNIQUE,   -- degenerate dimension
    date_key        INTEGER       NOT NULL REFERENCES dim_waktu (date_key),
    menu_key        INTEGER       NOT NULL REFERENCES dim_menu (menu_key),
    pelanggan_key   INTEGER       NOT NULL REFERENCES dim_pelanggan (pelanggan_key),
    proyek_key      INTEGER       NOT NULL REFERENCES dim_proyek (proyek_key),
    is_bawa_proyek  INTEGER       NOT NULL,
    jenis_transaksi VARCHAR(30)   NOT NULL,
    status          VARCHAR(30)   NOT NULL,
    qty             INTEGER       NOT NULL CHECK (qty > 0),
    subtotal        NUMERIC(14,2) NOT NULL
);

-- -----------------------------------------------------------------------------
-- 4. Pengisian tabel dimensi (DML)
-- -----------------------------------------------------------------------------

-- dim_waktu: seluruh atribut kalender diturunkan dari tanggal transaksi unik.
INSERT INTO dim_waktu (date_key, tanggal, hari, bulan, nama_bulan, tahun)
SELECT DISTINCT
    TO_CHAR(tgl_transaksi, 'YYYYMMDD')::INTEGER,
    tgl_transaksi,
    EXTRACT(DAY   FROM tgl_transaksi)::INTEGER,
    EXTRACT(MONTH FROM tgl_transaksi)::INTEGER,
    TO_CHAR(tgl_transaksi, 'FMMonth'),
    EXTRACT(YEAR  FROM tgl_transaksi)::INTEGER
FROM warung_clean;

-- dim_menu: satu baris per menu; apabila harga berubah, dipakai harga transaksi terbaru
-- agar hasil deterministik.
INSERT INTO dim_menu (nama_menu, kategori, harga_satuan)
SELECT DISTINCT ON (nama_menu) nama_menu, kategori, harga_satuan
FROM warung_clean
ORDER BY nama_menu, tgl_transaksi DESC, id_transaksi DESC;

-- dim_pelanggan: satu baris per pekerja; status mandor diambil dari transaksi terbaru.
INSERT INTO dim_pelanggan (nama_pekerja, is_mandor)
SELECT DISTINCT ON (nama_pekerja) nama_pekerja, is_mandor
FROM warung_clean
ORDER BY nama_pekerja, tgl_transaksi DESC, id_transaksi DESC;

-- dim_proyek: setiap pasangan unik (asal_proyek, nama_mandor).
INSERT INTO dim_proyek (asal_proyek, nama_mandor)
SELECT DISTINCT asal_proyek, nama_mandor
FROM warung_clean
ORDER BY asal_proyek, nama_mandor;

-- -----------------------------------------------------------------------------
-- 5. Pengisian tabel fakta (DML)
-- Natural key diganti surrogate key melalui INNER JOIN. Join ke dim_proyek wajib
-- mencocokkan DUA kolom (asal_proyek dan nama_mandor) agar tidak terjadi fan-out.
-- -----------------------------------------------------------------------------
INSERT INTO fact_penjualan (id_transaksi, date_key, menu_key, pelanggan_key, proyek_key,
                            is_bawa_proyek, jenis_transaksi, status, qty, subtotal)
SELECT s.id_transaksi,
       w.date_key,
       m.menu_key,
       p.pelanggan_key,
       pr.proyek_key,
       s.is_bawa_proyek,
       s.jenis_transaksi,
       s.status,
       s.qty,
       s.subtotal
FROM warung_clean s
JOIN dim_waktu     w  ON w.tanggal      = s.tgl_transaksi
JOIN dim_menu      m  ON m.nama_menu    = s.nama_menu
JOIN dim_pelanggan p  ON p.nama_pekerja = s.nama_pekerja
JOIN dim_proyek    pr ON pr.asal_proyek = s.asal_proyek
                     AND pr.nama_mandor = s.nama_mandor
ORDER BY s.id_transaksi;

-- -----------------------------------------------------------------------------
-- 6. Self-check otomatis
-- Menggagalkan (dan membatalkan) seluruh transaksi apabila jumlah baris atau total
-- omzet tabel fakta berbeda dari tabel staging.
-- -----------------------------------------------------------------------------
DO $$
DECLARE
    n_stg  BIGINT;  n_fact BIGINT;
    t_stg  NUMERIC; t_fact NUMERIC;
BEGIN
    SELECT COUNT(*), SUM(subtotal) INTO n_stg,  t_stg  FROM warung_clean;
    SELECT COUNT(*), SUM(subtotal) INTO n_fact, t_fact FROM fact_penjualan;

    IF n_stg <> 500 THEN
        RAISE EXCEPTION 'Jumlah baris warung_clean = %, seharusnya 500', n_stg;
    END IF;
    IF n_stg <> n_fact THEN
        RAISE EXCEPTION 'Jumlah baris tidak sama: warung_clean=% fact_penjualan=%', n_stg, n_fact;
    END IF;
    IF t_stg <> t_fact THEN
        RAISE EXCEPTION 'Total omzet tidak sama: warung_clean=% fact_penjualan=%', t_stg, t_fact;
    END IF;
    RAISE NOTICE 'Self-check lolos: % baris, total omzet %', n_fact, t_fact;
END $$;

COMMIT;

-- =============================================================================
-- 7. Kueri rekonsiliasi: warung_clean (staging) vs fact_penjualan (fakta)
-- Kolom selisih_* harus bernilai 0 dan status_rekonsiliasi harus 'SESUAI'.
-- =============================================================================
SELECT s.jumlah_baris  AS baris_staging,
       f.jumlah_baris  AS baris_fakta,
       s.total_omzet   AS omzet_staging,
       f.total_omzet   AS omzet_fakta,
       f.jumlah_baris - s.jumlah_baris AS selisih_baris,
       f.total_omzet  - s.total_omzet  AS selisih_omzet,
       CASE WHEN s.jumlah_baris = f.jumlah_baris AND s.total_omzet = f.total_omzet
            THEN 'SESUAI' ELSE 'TIDAK SESUAI' END AS status_rekonsiliasi
FROM (SELECT COUNT(*) AS jumlah_baris, SUM(subtotal) AS total_omzet FROM warung_clean)    s
CROSS JOIN
     (SELECT COUNT(*) AS jumlah_baris, SUM(subtotal) AS total_omzet FROM fact_penjualan) f;

-- Jumlah baris setiap tabel pada gudang data.
SELECT 'warung_clean' AS tabel, COUNT(*) AS jumlah_baris FROM warung_clean
UNION ALL SELECT 'dim_waktu',      COUNT(*) FROM dim_waktu
UNION ALL SELECT 'dim_menu',       COUNT(*) FROM dim_menu
UNION ALL SELECT 'dim_pelanggan',  COUNT(*) FROM dim_pelanggan
UNION ALL SELECT 'dim_proyek',     COUNT(*) FROM dim_proyek
UNION ALL SELECT 'fact_penjualan', COUNT(*) FROM fact_penjualan;

-- =============================================================================
-- 8. Contoh kueri analitik BI (acuan visualisasi Power BI)
-- =============================================================================

-- 8.1 Kartu KPI: total omzet, total porsi, total transaksi, rata-rata nilai transaksi.
SELECT SUM(subtotal)           AS total_omzet,
       SUM(qty)                AS total_porsi,
       COUNT(*)                AS total_transaksi,
       ROUND(AVG(subtotal), 2) AS rata_rata_nilai_transaksi
FROM fact_penjualan;

-- 8.2 Tren omzet bulanan (grafik garis/kolom; urutkan berdasarkan nomor bulan).
SELECT w.tahun, w.bulan, w.nama_bulan,
       SUM(f.subtotal) AS omzet,
       COUNT(*)        AS jumlah_transaksi
FROM fact_penjualan f
JOIN dim_waktu w ON w.date_key = f.date_key
GROUP BY w.tahun, w.bulan, w.nama_bulan
ORDER BY w.tahun, w.bulan;

-- 8.3 Omzet dan porsi terjual per menu dan kategori (grafik batang).
SELECT m.kategori, m.nama_menu,
       SUM(f.subtotal) AS omzet,
       SUM(f.qty)      AS total_porsi
FROM fact_penjualan f
JOIN dim_menu m ON m.menu_key = f.menu_key
GROUP BY m.kategori, m.nama_menu
ORDER BY omzet DESC;

-- 8.4 Distribusi status pembayaran (grafik donat). Baris Kasbon = pemantauan piutang.
SELECT status,
       COUNT(*)        AS jumlah_transaksi,
       SUM(subtotal)   AS total_nilai,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS persen_transaksi
FROM fact_penjualan
GROUP BY status
ORDER BY jumlah_transaksi DESC;

-- 8.5 Kontribusi omzet per asal proyek dan mandor (peringkat/treemap).
SELECT pr.asal_proyek, pr.nama_mandor,
       SUM(f.subtotal) AS omzet,
       ROUND(100.0 * SUM(f.subtotal) / SUM(SUM(f.subtotal)) OVER (), 2) AS persen_kontribusi
FROM fact_penjualan f
JOIN dim_proyek pr ON pr.proyek_key = f.proyek_key
GROUP BY pr.asal_proyek, pr.nama_mandor
ORDER BY omzet DESC;

-- 8.6 Omzet menurut jenis transaksi dan penanda bawa proyek (acuan slicer).
SELECT f.jenis_transaksi, f.is_bawa_proyek,
       SUM(f.subtotal) AS omzet,
       COUNT(*)        AS jumlah_transaksi
FROM fact_penjualan f
GROUP BY f.jenis_transaksi, f.is_bawa_proyek
ORDER BY f.jenis_transaksi, f.is_bawa_proyek;
