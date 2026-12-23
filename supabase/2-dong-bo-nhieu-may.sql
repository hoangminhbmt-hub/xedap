-- =====================================================================
--  ĐỒNG BỘ GIỮA CÁC ĐIỆN THOẠI (Nhắc việc, sau này thêm Hành Trình)
--  Dán toàn bộ vào Supabase > SQL Editor > Run.
--
--  - Chỉ tạo MỘT bảng mới app_sync và một hàm app_sync_push.
--    KHÔNG đụng bảng nào của nhà cho thuê, hồ cá, gateway.
--  - Mỗi tài khoản chỉ đọc và ghi được dữ liệu của chính mình.
--  - Chạy lại nhiều lần cũng không mất dữ liệu.
--  - Gỡ bỏ (MẤT dữ liệu trên mạng, dữ liệu trên điện thoại vẫn còn):
--      drop function public.app_sync_push(text, jsonb);
--      drop table public.app_sync;
--      drop sequence public.app_sync_rev;
-- =====================================================================

create sequence if not exists public.app_sync_rev;

create table if not exists public.app_sync (
  user_id  uuid    not null references auth.users (id) on delete cascade,
  app      text    not null check (app in ('nhacviec', 'hanhtrinh')),
  id       text    not null check (length(id) between 1 and 100),
  data     jsonb,                        -- null khi đã xóa
  deleted  boolean not null default false,
  mtime    bigint  not null,             -- lúc sửa trên điện thoại (mili giây)
  rev      bigint  not null,             -- số thứ tự máy chủ cấp, để máy khác biết có gì mới
  primary key (user_id, app, id)
);
create index if not exists app_sync_pull on public.app_sync (user_id, app, rev);

-- Khách không đăng nhập: không được gì. Đã đăng nhập: chỉ ĐỌC dòng của mình,
-- còn ghi thì phải qua hàm bên dưới.
alter table public.app_sync enable row level security;
revoke all on public.app_sync from anon, authenticated;
grant select on public.app_sync to authenticated;
revoke all on sequence public.app_sync_rev from anon, authenticated;

drop policy if exists app_sync_doc_cua_minh on public.app_sync;
create policy app_sync_doc_cua_minh on public.app_sync
  for select to authenticated
  using (user_id = (select auth.uid()));

-- Nhận các mục vừa sửa. Mục nào trên mạng mới hơn thì giữ, không ghi đè.
create or replace function public.app_sync_push(p_app text, p_rows jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_now bigint := floor(extract(epoch from clock_timestamp()) * 1000)::bigint;
  r jsonb;
begin
  if v_uid is null then
    raise exception 'chua dang nhap' using errcode = '42501';
  end if;
  if jsonb_typeof(p_rows) is distinct from 'array' or jsonb_array_length(p_rows) > 500 then
    raise exception 'du lieu khong hop le' using errcode = '22023';
  end if;

  -- Hai máy gửi cùng lúc thì lần lượt từng máy, để số thứ tự không bị nhảy cóc
  perform pg_advisory_xact_lock(hashtextextended('app_sync:' || v_uid::text, 0));

  for r in select value from jsonb_array_elements(p_rows) loop
    insert into public.app_sync as s (user_id, app, id, data, deleted, mtime, rev)
    values (
      v_uid,
      p_app,
      r ->> 'id',
      case when coalesce((r ->> 'deleted')::boolean, false) then null else r -> 'data' end,
      coalesce((r ->> 'deleted')::boolean, false),
      -- đồng hồ điện thoại chạy nhanh thì lấy giờ máy chủ
      least((r ->> 'mtime')::bigint, v_now),
      nextval('public.app_sync_rev')
    )
    on conflict (user_id, app, id) do update
      set data = excluded.data,
          deleted = excluded.deleted,
          mtime = excluded.mtime,
          rev = excluded.rev
      where excluded.mtime > s.mtime;
  end loop;
end;
$$;

revoke all on function public.app_sync_push(text, jsonb) from public, anon;
grant execute on function public.app_sync_push(text, jsonb) to authenticated;

-- Báo cho máy chủ biết có bảng mới
notify pgrst, 'reload schema';

select 'XONG - da tao bang dong bo' as ket_qua;
