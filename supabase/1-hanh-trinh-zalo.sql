-- =====================================================================
--  HÀNH TRÌNH -> ZALO: ứng dụng điện thoại tự nhắn Zalo khi đến hạn bảo dưỡng
--  Dán toàn bộ vào Supabase > SQL Editor > Run (chạy MỘT lần).
--  Kết quả cuối cùng là MÃ GHÉP NỐI 8 số: nhập mã này vào app
--  (Cài đặt > Bảo dưỡng > Tự động nhắc > Zalo).
--
--  - Dùng lại hàm iot_zalo_send có sẵn (bot Zalo của hồ cá / nhà cho thuê).
--  - KHÔNG đụng bảng thiết bị, iot_push, iot_check_job -> không có tin
--    "MẤT KẾT NỐI" cho điện thoại.
--  - Chống lạm dụng: tối đa 20 tin/ngày; sai mã quá 30 lần/ngày thì khoá
--    đến hôm sau. Mã chỉ lưu dạng băm (sha256), không lưu mã gốc.
--  - Chạy lại file này = tạo MÃ MỚI (mã cũ hết hiệu lực, nhập lại vào app).
--  - Gỡ bỏ: drop function public.xedap_app_notify(text, text);
--           drop table public.xedap_app;
-- =====================================================================

create table if not exists public.xedap_app (
  id          int primary key default 1 check (id = 1),
  key_hash    text not null,
  day         date,
  sent_today  int not null default 0,
  bad_today   int not null default 0,
  last_sent   timestamptz,
  created_at  timestamptz not null default now()
);
-- Bật RLS, không tạo policy -> khách (anon) không đọc/ghi trực tiếp được bảng
alter table public.xedap_app enable row level security;
revoke all on public.xedap_app from anon, authenticated;

create or replace function public.xedap_app_notify(p_key text, p_msg text)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.xedap_app%rowtype;
  v_msg text;
begin
  select * into r from public.xedap_app where id = 1 for update;
  if not found then
    return 'chua-dang-ky';
  end if;

  if r.day is distinct from current_date then
    update public.xedap_app set day = current_date, sent_today = 0, bad_today = 0 where id = 1;
    r.sent_today := 0;
    r.bad_today := 0;
  end if;

  if r.bad_today >= 30 then
    return 'khoa-tam';
  end if;

  if encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex') <> r.key_hash then
    update public.xedap_app set bad_today = bad_today + 1 where id = 1;
    return 'sai-ma';
  end if;

  if r.sent_today >= 20 then
    return 'qua-gioi-han';
  end if;

  v_msg := left(coalesce(p_msg, ''), 1000);
  if v_msg = '' then
    return 'trong';
  end if;
  if v_msg not like '[Hành Trình]%' then
    v_msg := '[Hành Trình] ' || v_msg;
  end if;

  update public.xedap_app set sent_today = sent_today + 1, last_sent = now() where id = 1;
  perform public.iot_zalo_send(v_msg);
  return 'ok';
end;
$$;

revoke all on function public.xedap_app_notify(text, text) from public;
grant execute on function public.xedap_app_notify(text, text) to anon, authenticated;

-- Tạo (hoặc đổi) mã ghép nối và hiện ra
with c as materialized (
  select lpad((floor(random() * 100000000))::bigint::text, 8, '0') as code
), up as (
  insert into public.xedap_app (id, key_hash)
  select 1, encode(sha256(convert_to(code, 'UTF8')), 'hex') from c
  on conflict (id) do update set key_hash = excluded.key_hash, bad_today = 0
  returning 1
)
select c.code as "MA GHEP NOI - nhap vao app Hanh Trinh"
from c, up;
