-- S1-10: test data for the dev project. Never run this on production.
--
-- Two universities, so tenant isolation can be tested (a user of one must
-- never see the other). Fixed ids keep tests and docs repeatable.
-- Safe to run more than once. Run after all migrations.

insert into public.universities (id, name, code, country, domain)
values
  ('11111111-1111-4111-8111-111111111111',
   'DHA Suffa University', 'DSU', 'PK', 'dsu.edu.pk'),
  -- Fictional second tenant. The .test domain is reserved and never real.
  ('22222222-2222-4222-8222-222222222222',
   'eduSync Test University', 'ETU', 'PK', 'etu.edusync.test')
on conflict (code) do update
  set name = excluded.name,
      country = excluded.country,
      domain = excluded.domain;

-- TEN-02: allowed email domains.
insert into public.university_domains (domain, university_id)
values
  ('dsu.edu.pk', '11111111-1111-4111-8111-111111111111'),
  ('etu.edusync.test', '22222222-2222-4222-8222-222222222222')
on conflict (domain) do nothing;
