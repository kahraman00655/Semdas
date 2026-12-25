-- Bağlantı koparsa mesaj güvenle yeniden denenebilir: her gönderimin kendi numarası (nonce) vardır.
alter table private.messages add column nonce uuid;
alter table private.messages add constraint messages_sender_nonce_key unique (sender, nonce);
drop function public.send_message(uuid, text);
create function public.send_message(p_match uuid, p_body text, p_nonce uuid default null) returns jsonb language plpgsql security definer set search_path = '' as
$$ declare me private.presence := private.require_city(); m private.matches; g private.messages; begin
     m := private.my_match(me.user_id, p_match);
     -- Aynı mesaj yeniden denenirse (yanıt yolda kaybolduysa) ikinci kez yazılmaz.
     if p_nonce is not null then
       select * into g from private.messages where sender = me.user_id and nonce = p_nonce;
       if found then return private.message_json(g, me.user_id); end if;
     end if;
     p_body := btrim(p_body, E' \n\t');
     if p_body is null or char_length(p_body) not between 1 and 1000 then perform private.fail('bad_message'); end if;
     if (select count(*) from private.messages where sender = me.user_id and created_at > now() - interval '1 minute') >= 30 then
       perform private.fail('rate_limit');
     end if;
     insert into private.messages (match_id, sender, body, nonce) values (m.id, me.user_id, p_body, p_nonce)
       on conflict (sender, nonce) do update set nonce = excluded.nonce returning * into g;
     return private.message_json(g, me.user_id);
   end $$;
revoke all on function public.send_message(uuid, text, uuid) from public, anon, authenticated;
grant execute on function public.send_message(uuid, text, uuid) to authenticated;
