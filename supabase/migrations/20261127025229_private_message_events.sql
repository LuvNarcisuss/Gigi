-- Postgres Changes cannot apply row-level filters to deleted rows. The Gigi client only needs inserts and updates.
alter publication supabase_realtime set (publish='insert, update');
