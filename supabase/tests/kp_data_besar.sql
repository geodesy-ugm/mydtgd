-- Data uji kinerja KP: 7 periode tambahan (2018/2019 … 2024/2025), masing-masing 55 kelompok × ±2–3 mahasiswa
-- (≈ 900 mahasiswa baru), semua penilaian final (6 + 8 skor per mahasiswa). HANYA untuk DB uji lokal.
\set QUIET 1
do $$
declare
  y int; v_per uuid; v_src uuid := (select id from sipintas.kp_periode where kode = '2025/2026');
  k record; v_kid int; g int; j int; v_kel uuid; v_mhs uuid; n int; dosen uuid[];
begin
  select array_agg(orang_id) into dosen from core.dosen;
  for y in 2018..2024 loop
    insert into sipintas.kp_periode (kode, nama, status, dikunci, sumber)
    values (y || '/' || (y + 1), 'Kerja Praktik ' || y || '/' || (y + 1), 'selesai', false, 'sipintas') returning id into v_per;
    for k in select * from sipintas.kp_komponen where periode_id = v_src order by urutan loop
      insert into sipintas.kp_komponen (periode_id, kode, nama, urutan, bobot, peran_penilai, skala_respon, dibuka)
      values (v_per, k.kode, k.nama, k.urutan, k.bobot, k.peran_penilai, k.skala_respon, true) returning id into v_kid;
      insert into sipintas.kp_butir (komponen_id, no, pi, clo, uraian, rubrik, label_form, bobot)
      select v_kid, b.no, b.pi, b.clo, b.uraian, b.rubrik, b.label_form, b.bobot from sipintas.kp_butir b where b.komponen_id = k.id;
    end loop;
    for g in 1..55 loop
      insert into sipintas.kp_kelompok (periode_id, no, pembimbing_id, instansi, tanggal_mulai, tanggal_selesai, judul_usulan)
      values (v_per, g, dosen[1 + (g % array_length(dosen, 1))], 'Instansi uji ' || g, make_date(y, 12, 1), make_date(y + 1, 1, 31), 'Topik uji ' || g)
      returning id into v_kel;
      n := 2 + (g % 2);
      for j in 1..n loop
        insert into core.orang (nama, catatan) values ('Mhs Uji ' || y || '-' || g || '-' || j, 'uji kinerja KP') returning id into v_mhs;
        insert into core.mahasiswa (orang_id, nim, angkatan, jenjang)
        values (v_mhs, lpad(((y - 3) % 100)::text, 2, '0') || '/' || (700000 + y * 100 + g * 3 + j - 201800)::text || '/TK/' || (70000 + (y % 10) * 1000 + g * 3 + j)::text, y - 3, 'S1');
        insert into sipintas.kp_anggota (kelompok_id, mahasiswa_id, periode_id, urutan) values (v_kel, v_mhs, v_per, j);
        insert into sipintas.kp_nilai (penilaian_id, mahasiswa_id, butir_id, skor)
        select p.id, v_mhs, b.id, 70 + ((g * 7 + j * 3 + b.no * 5) % 25)
        from sipintas.kp_penilaian p join sipintas.kp_butir b on b.komponen_id = p.komponen_id where p.kelompok_id = v_kel;
      end loop;
      update sipintas.kp_penilaian set dikunci = true, dikirim_at = now(), tanggal = make_date(y + 1, 2, 15) where kelompok_id = v_kel;
    end loop;
  end loop;
end $$;
analyze;
select (select count(*) from sipintas.kp_periode) as periode, (select count(*) from sipintas.kp_anggota) as anggota,
       (select count(*) from sipintas.kp_nilai) as skor;
