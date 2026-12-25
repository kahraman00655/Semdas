#!/bin/bash
# Bütün SQL dosyalarını sırayla tek dosyada birleştirir: supabase/kurulum.sql
cd "$(dirname "$0")/.."
{ echo "-- Semtdaş: yeni bir Supabase projesi için tek seferlik kurulum. Elle düzenleme; scripts/kurulum-dosyasi.sh üretir."; echo "begin;"; cat supabase/migrations/*.sql supabase/demo.sql; echo "commit;"; } > supabase/kurulum.sql
