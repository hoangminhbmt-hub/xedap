-- CHỈ XEM, KHÔNG THAY ĐỔI GÌ. Dán vào Supabase > SQL Editor > Run,
-- rồi chụp màn hình (hoặc chép) kết quả gửi lại cho Claude.

select p.proname                                   as ten_ham,
       pg_get_function_identity_arguments(p.oid)   as tham_so,
       left(pg_get_functiondef(p.oid), 1500)       as noi_dung
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and (p.proname ilike '%zalo%' or p.proname ilike 'iot_%')
order by p.proname;
