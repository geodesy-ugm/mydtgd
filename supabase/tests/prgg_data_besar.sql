-- Data uji kinerja PRGG: 10 periode tambahan (2026/2027 … 2035/2036), masing-masing PRGG I & PRGG II,
-- 30 kelompok × 5 mahasiswa (= 1.500 mahasiswa baru), 3 peran × 11 CPMK per mata kuliah, semua final
-- (± 99 ribu skor). Mensimulasikan ±10 tahun pemakaian. HANYA untuk DB uji lokal.
\set QUIET 1
do $$
declare
  y int; v_per uuid; v_src_mk int := (select m.id from sipintas.prgg_mk m join sipintas.prgg_periode p on p.id = m.periode_id where p.kode = '2025/2026' limit 1);
  mk record; v_mk int; g int; j int; v_kel uuid; v_mhs uuid; dosen uuid[]; nd int; k record;
begin
  select array_agg(orang_id order by kode_dosen) into dosen from core.dosen where kode_dosen is not null;
  nd := array_length(dosen, 1);
  for y in 2026..2035 loop
    insert into sipintas.prgg_periode (kode, nama, status, dikunci, sumber)
    values (y || '/' || (y + 1), 'PRGG ' || y || '/' || (y + 1), 'selesai', false, 'sipintas') returning id into v_per;
    for mk in select * from (values ('prgg1', 'PRGG I', 1, 7), ('prgg2', 'PRGG II', 2, 8)) t(kode, nama, urutan, sem) loop
      insert into sipintas.prgg_mk (periode_id, kode, nama, urutan, semester_ke) values (v_per, mk.kode, mk.nama, mk.urutan, mk.sem) returning id into v_mk;
      insert into sipintas.prgg_komponen (periode_id, mk_id, kode, nama, urutan, bobot, peran_penilai, dibuka)
      select v_per, v_mk, x.kode, x.nama, x.urutan, x.bobot, x.peran_penilai, true from sipintas.prgg_komponen x where x.mk_id = v_src_mk;
      insert into sipintas.prgg_butir (periode_id, mk_id, no, pi, clo, uraian, rubrik, bobot)
      select v_per, v_mk, b.no, b.pi, b.clo, b.uraian, b.rubrik, b.bobot from sipintas.prgg_butir b where b.mk_id = v_src_mk;
    end loop;
    for g in 1..30 loop
      insert into sipintas.prgg_kelompok (periode_id, no, judul) values (v_per, g, 'Topik uji ' || y || '-' || g) returning id into v_kel;
      for j in 1..5 loop
        insert into core.orang (nama, catatan) values ('Mhs PRGG Uji ' || y || '-' || g || '-' || j, 'uji kinerja PRGG') returning id into v_mhs;
        insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
        values (v_mhs, lpad(((y - 4) % 100)::text, 2, '0') || '/' || (800000 + (y - 2026) * 1000 + g * 10 + j)::text || '/TK/' || (80000 + (y - 2026) * 1000 + g * 10 + j)::text, y - 4, 'S1');
        insert into sipintas.prgg_anggota (kelompok_id, mahasiswa_id, periode_id, urutan) values (v_kel, v_mhs, v_per, j);
      end loop;
      -- penugasan: tiga dosen berbeda per kelompok, sama untuk PRGG I & II
      for k in select x.id, x.urutan from sipintas.prgg_komponen x where x.periode_id = v_per loop
        insert into sipintas.prgg_penilaian (kelompok_id, komponen_id, penilai_id, dikunci, dikirim_at, tanggal, sumber)
        values (v_kel, k.id, dosen[1 + ((g * 3 + k.urutan) % nd)], true, now(), make_date(y + 1, 1, 20), 'sipintas');
      end loop;
      insert into sipintas.prgg_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
      select p.id, a.mahasiswa_id, b.id, 70 + ((g * 7 + a.urutan * 3 + b.no * 5) % 25)
      from sipintas.prgg_penilaian p join sipintas.prgg_komponen x on x.id = p.komponen_id
      join sipintas.prgg_butir b on b.mk_id = x.mk_id
      join sipintas.prgg_anggota a on a.kelompok_id = p.kelompok_id
      where p.kelompok_id = v_kel;
    end loop;
  end loop;
end $$;
analyze;
select (select count(*) from sipintas.prgg_periode) as periode, (select count(*) from sipintas.prgg_mk) as mata_kuliah,
       (select count(*) from sipintas.prgg_anggota) as anggota, (select count(*) from sipintas.prgg_nilai) as skor;
