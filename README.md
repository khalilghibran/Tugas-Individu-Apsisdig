# Unit Aritmetika Running-Sum 10 Bit

Khalil Ghibran · 101032400220 · TK-48-05 · Telkom University

Modul menghitung jumlah berjalan filter moving average empat sampel. FSM eksternal mengaktifkan `do_sub` untuk mengurangi sampel tertua, lalu `do_add` untuk memasukkan sampel terbaru. Akumulator 10 bit memiliki reset sinkron aktif rendah.

| Berkas | Peran |
|---|---|
| `src/maf_arithmetic.v` | Modul Verilog-2001 yang dapat disintesis |
| `tb/tb_maf_arithmetic.v` | Testbench Verilog-2001 dengan 11 kategori pemeriksaan |
| `tb/golden_model_arithmetic.py` | Pembangkitan vektor acuan |
| `fpga/` | Proyek Quartus Prime untuk Cyclone V 5CGXFC7D6F27C6 |
| `librelane/config.json` | Konfigurasi RTL-to-GDSII SKY130A dengan periode 40 ns |
| [Laporan PDF](Tugas_Verilog_to_Synthesis_FPGA_and_GDS_Khalil_Ghibran_101032400220.pdf) | Hasil, gambar, dan pembahasan |

## Simulasi

Jalankan dari direktori proyek menggunakan Python 3 dan Icarus Verilog.

```sh
mkdir -p results/simulation
python3 tb/golden_model_arithmetic.py
iverilog -g2001 -Wall -s tb_maf_arithmetic \
    -o results/simulation/maf_arithmetic.out src/maf_arithmetic.v tb/tb_maf_arithmetic.v
vvp results/simulation/maf_arithmetic.out | tee results/simulation/simulation.log
grep -E 'Errors: 0.*RESULT: PASS' results/simulation/simulation.log
```

Hasil rujukan adalah 5.076 pemeriksaan dengan nol galat dan 11 kategori lulus.

## FPGA

Gunakan Quartus Prime Lite 24.1std dengan dukungan Cyclone V.

```sh
quartus_sh -t fpga/compile_quartus.tcl
```

Quartus menulis laporan ke `fpga/output_files/`. Perangkat dan pin pada papan fisik perlu dikonfirmasi sebelum memakai bitstream hasil kompilasi.

## ASIC

Jalankan perintah berikut dari direktori proyek dengan LibreLane 3.1.1 dan PDK SKY130A aktif.

```sh
librelane --pdk sky130A --scl sky130_fd_sc_hd librelane/config.json
```

Hasil fisik dalam PDF berasal dari run arsip dengan RTL SystemVerilog pada periode 40 ns. RTL Verilog-2001 terbukti ekuivalen dengan RTL arsip, dan netlist akhir lulus simulasi fungsional. Run fisik dengan `src/maf_arithmetic.v` belum selesai.
