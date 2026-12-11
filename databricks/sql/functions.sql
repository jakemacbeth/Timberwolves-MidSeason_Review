
--  Three season encodings arrive from bronze and all normalize through here:
--    standings.SeasonID      "22024"       -> digits 2-5 are the start year
--    game_id                 "0022400123"  -> digits 4-5 are the start year
--    envelope `season` field "2024-25"     -> already canonical

CREATE SCHEMA IF NOT EXISTS nba.silver;

CREATE OR REPLACE FUNCTION nba.silver.season_label(start_year INT)
RETURNS STRING
COMMENT 'NBA season label from the starting calendar year. 2024 -> "2024-25".'
RETURN CASE
         WHEN start_year IS NULL THEN NULL
         ELSE concat(CAST(start_year AS STRING), '-',
                     lpad(CAST(mod(start_year + 1, 100) AS STRING), 2, '0'))
       END;