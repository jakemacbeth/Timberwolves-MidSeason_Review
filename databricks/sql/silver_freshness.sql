CREATE OR REPLACE VIEW nba.silver.table_freshness AS
SELECT 'team_descriptions' AS table_name, count(*) AS row_count,
       max(silver_loaded_at) AS loaded_at, max(updated_at_utc) AS source_at,
       CAST(NULL AS DATE) AS max_game_date
FROM nba.silver.team_descriptions
UNION ALL
SELECT 'games', count(*), max(silver_loaded_at), max(updated_at_utc), max(game_date)
FROM nba.silver.games
UNION ALL
SELECT 'player_index', count(*), max(silver_loaded_at), max(updated_at_utc), CAST(NULL AS DATE)
FROM nba.silver.player_index
UNION ALL
SELECT 'team_boxscores', count(*), max(silver_loaded_at), max(updated_at_utc), max(game_date)
FROM nba.silver.team_boxscores
UNION ALL
SELECT 'player_boxscores', count(*), max(silver_loaded_at), max(updated_at_utc), max(game_date)
FROM nba.silver.player_boxscores
UNION ALL
SELECT 'win_stats', count(*), max(silver_loaded_at), max(updated_at_utc), CAST(NULL AS DATE)
FROM nba.silver.win_stats
UNION ALL
SELECT 'team_season_stats', count(*), max(silver_loaded_at), max(updated_at_utc), CAST(NULL AS DATE)
FROM nba.silver.team_season_stats;


-- One row. This is the "data as of" tile.
-- min(), not max(): a partial failure must surface the OLDEST component
-- rather than hide behind a table that did refresh.
CREATE OR REPLACE VIEW nba.silver.data_freshness AS
SELECT
  min(loaded_at)                                              AS data_as_of,
  max(loaded_at)                                              AS newest_table_loaded,
  CAST(round((unix_timestamp(max(loaded_at))
            - unix_timestamp(min(loaded_at))) / 3600.0, 1) AS DOUBLE)
                                                              AS publish_spread_hours,
  CAST(round((unix_timestamp(current_timestamp())
            - unix_timestamp(min(loaded_at))) / 3600.0, 1) AS DOUBLE)
                                                              AS hours_since_oldest_load,
  max(max_game_date)                                          AS newest_game_date,
  datediff(current_date(), max(max_game_date))                AS days_behind_today,
  count_if(max_game_date IS NOT NULL
           AND max_game_date <> (SELECT max(max_game_date) FROM nba.silver.table_freshness))
                                                              AS game_grain_tables_in_skew,
  count_if(row_count = 0)                                     AS empty_tables,
  CASE
    WHEN count_if(row_count = 0) > 0                                      THEN 'EMPTY_TABLE'
    WHEN count_if(max_game_date IS NOT NULL
         AND max_game_date <> (SELECT max(max_game_date)
                               FROM nba.silver.table_freshness)) > 0      THEN 'TABLES_IN_SKEW'
    WHEN (unix_timestamp(current_timestamp())
        - unix_timestamp(min(loaded_at))) / 3600.0 > 36                    THEN 'STALE_36H'
    ELSE 'OK'
  END                                                         AS freshness
FROM nba.silver.table_freshness;

-- Dashboard tile:
--   SELECT data_as_of, days_behind_today, freshness FROM nba.silver.data_freshness;
-- Alert:
--   SELECT * FROM nba.silver.data_freshness WHERE freshness <> 'OK';



--  SKEW AND FRESHNESS ASSERTIONS
--
--  For the non-pipeline path, or as a belt-and-braces check after a refresh.
--  Aggregate rules, so they cannot be expectations -- these are what
--  publish_gate covers declaratively once you adopt it.


SELECT assert_true(
  (SELECT game_grain_tables_in_skew FROM nba.silver.data_freshness) = 0,
  concat('silver tables disagree on the newest game date: ',
         (SELECT concat_ws(', ', collect_list(concat(table_name, '=', CAST(max_game_date AS STRING))))
          FROM nba.silver.table_freshness WHERE max_game_date IS NOT NULL)));

SELECT assert_true(
  (SELECT empty_tables FROM nba.silver.data_freshness) = 0,
  concat('a silver table is empty: ',
         (SELECT concat_ws(', ', collect_list(table_name))
          FROM nba.silver.table_freshness WHERE row_count = 0)));

SELECT assert_true(
  (SELECT publish_spread_hours FROM nba.silver.data_freshness) <= 2,
  concat('silver tables were published more than 2h apart (',
         CAST((SELECT publish_spread_hours FROM nba.silver.data_freshness) AS STRING),
         'h) -- a partial failure is likely'));