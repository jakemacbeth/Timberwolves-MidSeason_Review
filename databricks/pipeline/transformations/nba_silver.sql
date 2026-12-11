-- team_descriptions (staged)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.team_descriptions_staged (
  season            STRING,
  team_id           STRING,
  team_city         STRING,
  team_name         STRING,
  team_abbreviation STRING,
  conference        STRING,
  division          STRING,
  updated_at_utc    TIMESTAMP,
  silver_loaded_at  TIMESTAMP,
  CONSTRAINT valid_keys EXPECT (
      coalesce(season RLIKE '^[0-9]{4}-[0-9]{2}$' AND team_id RLIKE '^[0-9]+$', false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(team_id AS BIGINT) BETWEEN 1610612737 AND 1610612766, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT identity_present EXPECT (
      coalesce(team_city IS NOT NULL AND team_name IS NOT NULL, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT valid_conference_and_division EXPECT (
      coalesce(conference IN ('East','West'), true)
      AND coalesce(division IN ('Atlantic','Central','Southeast','Northwest','Pacific','Southwest'), true)
  ) ON VIOLATION FAIL UPDATE
)
COMMENT 'Team dimension. One row per team per season. Staged, validated by publish_gate.'
AS
WITH standings_b AS (
  SELECT *
  FROM nba.bronze.standings
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY SeasonID, TeamID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
),
abbrev AS (
  SELECT
    nba.silver.season_label(2000 + TRY_CAST(substring(GAME_ID, 4, 2) AS INT)) AS season,
    TEAM_ID                                                                   AS team_id,
    max(TEAM_ABBREVIATION)                                                    AS team_abbreviation
  FROM nba.bronze.team_trad
  WHERE GAME_ID IS NOT NULL AND TEAM_ID IS NOT NULL
  GROUP BY 1, 2
)
SELECT
  nba.silver.season_label(TRY_CAST(substring(s.SeasonID, 2, 4) AS INT))  AS season,
  s.TeamID                                                               AS team_id,
  s.TeamCity                                                             AS team_city,
  s.TeamName                                                             AS team_name,
  a.team_abbreviation                                                    AS team_abbreviation,
  s.Conference                                                           AS conference,
  s.Division                                                             AS division,
  TRY_CAST(s.updated_at_utc AS TIMESTAMP)                                AS updated_at_utc,
  current_timestamp()                                                    AS silver_loaded_at
FROM standings_b s
LEFT JOIN abbrev a
  ON a.season  = nba.silver.season_label(TRY_CAST(substring(s.SeasonID, 2, 4) AS INT))
 AND a.team_id = s.TeamID;


-- Games Dimension;

-- games (staged)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.games_staged (
  game_id          STRING,
  season           STRING,
  game_date        DATE,
  season_type      STRING,
  home_team_id     STRING,
  away_team_id     STRING,
  updated_at_utc   TIMESTAMP,
  silver_loaded_at TIMESTAMP,
  CONSTRAINT valid_keys EXPECT (
      coalesce(game_id RLIKE '^[0-9]{10}$'
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND game_date IS NOT NULL, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT game_date_plausible EXPECT (
      coalesce(game_date BETWEEN DATE'1946-11-01' AND date_add(current_date(), 400), true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT known_season_type EXPECT (
      coalesce(season_type IN ('preseason','regular','all_star','playoffs','play_in'), true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT two_distinct_teams EXPECT (
      coalesce(home_team_id IS NOT NULL
      AND away_team_id IS NOT NULL
      AND home_team_id <> away_team_id, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT known_franchises EXPECT (
      coalesce(TRY_CAST(home_team_id AS BIGINT) BETWEEN 1610612737 AND 1610612766, true)
      AND coalesce(TRY_CAST(away_team_id AS BIGINT) BETWEEN 1610612737 AND 1610612766, true)
  ) ON VIOLATION FAIL UPDATE
)
COMMENT 'Game dimension. One row per game. Staged, validated by publish_gate.'
AS
WITH team_trad_b AS (
  SELECT *
  FROM nba.bronze.team_trad
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY GAME_ID, TEAM_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
)
SELECT
  t.GAME_ID                                                                        AS game_id,
  max(nba.silver.season_label(2000 + TRY_CAST(substring(t.GAME_ID, 4, 2) AS INT))) AS season,
  max(TRY_CAST(t.GAME_DATE AS DATE))                                               AS game_date,
  max(CASE substring(t.GAME_ID, 3, 1)
        WHEN '1' THEN 'preseason'
        WHEN '2' THEN 'regular'
        WHEN '3' THEN 'all_star'
        WHEN '4' THEN 'playoffs'
        WHEN '5' THEN 'play_in'
        ELSE concat('unknown_', substring(t.GAME_ID, 3, 1))
      END)                                                                         AS season_type,
  max(CASE WHEN t.MATCHUP LIKE '%vs.%' THEN t.TEAM_ID END)                         AS home_team_id,
  max(CASE WHEN t.MATCHUP LIKE '%@%'   THEN t.TEAM_ID END)                         AS away_team_id,
  max(TRY_CAST(t.updated_at_utc AS TIMESTAMP))                                     AS updated_at_utc,
  current_timestamp()                                                              AS silver_loaded_at
FROM team_trad_b t
GROUP BY t.GAME_ID;


-- Player Dimension;

-- player_index (staged)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.player_index_staged (
  season            STRING,
  player_id         STRING,
  player_last_name  STRING,
  player_first_name STRING,
  player_name       STRING,
  team_id           STRING,
  jersey_number     STRING,
  position          STRING,
  height            STRING,
  weight            INT,
  college           STRING,
  country           STRING,
  draft_year        INT,
  draft_round       INT,
  draft_number      INT,
  roster_status     INT,
  from_year         INT,
  to_year           INT,
  updated_at_utc    TIMESTAMP,
  silver_loaded_at  TIMESTAMP,
  CONSTRAINT valid_keys EXPECT (
      coalesce(season RLIKE '^[0-9]{4}-[0-9]{2}$' AND player_id RLIKE '^[0-9]+$', false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT known_or_unsigned_franchise EXPECT (
      coalesce(TRY_CAST(team_id AS BIGINT) = 0 OR TRY_CAST(team_id AS BIGINT) BETWEEN 1610612737 AND 1610612766, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT height_and_weight_plausible EXPECT (
      coalesce(height RLIKE '^[0-9]-[0-9]{1,2}$', true)
      AND coalesce(weight BETWEEN 120 AND 400, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT draft_values_plausible EXPECT (
      coalesce(draft_round BETWEEN 1 AND 2, true)
      AND coalesce(draft_number BETWEEN 1 AND 75, true)
      AND coalesce(draft_year BETWEEN 1947 AND 2100, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT career_years_ordered EXPECT (
      coalesce(from_year BETWEEN 1946 AND 2100, true)
      AND coalesce(to_year BETWEEN 1946 AND 2100, true)
      AND coalesce(from_year <= to_year, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT roster_status_is_flag EXPECT (
      coalesce(roster_status IN (0, 1), true)
  ) ON VIOLATION FAIL UPDATE
)
COMMENT 'Player dimension. One row per player per season. Staged, validated by publish_gate.'
AS
WITH player_index_b AS (
  SELECT *
  FROM nba.bronze.player_index
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY season, PERSON_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
)
SELECT
  CAST(p.season AS STRING)                                  AS season,
  p.PERSON_ID                                               AS player_id,
  p.PLAYER_LAST_NAME                                        AS player_last_name,
  p.PLAYER_FIRST_NAME                                       AS player_first_name,
  concat_ws(' ', p.PLAYER_FIRST_NAME, p.PLAYER_LAST_NAME)   AS player_name,
  p.TEAM_ID                                                 AS team_id,
  p.JERSEY_NUMBER                                           AS jersey_number,
  p.POSITION                                                AS position,
  p.HEIGHT                                                  AS height,
  TRY_CAST(p.WEIGHT AS INT)                                 AS weight,
  p.COLLEGE                                                 AS college,
  p.COUNTRY                                                 AS country,
  TRY_CAST(p.DRAFT_YEAR AS INT)                             AS draft_year,
  TRY_CAST(p.DRAFT_ROUND AS INT)                            AS draft_round,
  TRY_CAST(p.DRAFT_NUMBER AS INT)                           AS draft_number,
  TRY_CAST(TRY_CAST(p.ROSTER_STATUS AS DOUBLE) AS INT)      AS roster_status,
  TRY_CAST(p.FROM_YEAR AS INT)                              AS from_year,
  TRY_CAST(p.TO_YEAR AS INT)                                AS to_year,
  TRY_CAST(p.updated_at_utc AS TIMESTAMP)                   AS updated_at_utc,
  current_timestamp()                                       AS silver_loaded_at
FROM player_index_b p;


-- Team Boxscores;

-- team_boxscores (staged)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.team_boxscores_staged (
  game_id            STRING,
  team_id            STRING,
  season             STRING,
  game_date          DATE,
  is_home            BOOLEAN,
  wl                 STRING,
  fgm                INT,
  fga                INT,
  fg_pct             DOUBLE,
  fg3m               INT,
  fg3a               INT,
  fg3_pct            DOUBLE,
  ftm                INT,
  fta                INT,
  ft_pct             DOUBLE,
  oreb               INT,
  dreb               INT,
  reb                INT,
  ast                INT,
  stl                INT,
  blk                INT,
  tov                INT,
  pf                 INT,
  pts                INT,
  plus_minus         INT,
  off_rating         DOUBLE,
  def_rating         DOUBLE,
  net_rating         DOUBLE,
  ast_pct            DOUBLE,
  ast_to             DOUBLE,
  ast_ratio          DOUBLE,
  oreb_pct           DOUBLE,
  dreb_pct           DOUBLE,
  reb_pct            DOUBLE,
  tm_tov_pct         DOUBLE,
  ts_pct             DOUBLE,
  pace               DOUBLE,
  pace_per40         DOUBLE,
  poss               INT,
  pie                DOUBLE,
  advanced_available BOOLEAN,
  updated_at_utc     TIMESTAMP,
  silver_loaded_at   TIMESTAMP,
  CONSTRAINT valid_keys EXPECT (
      coalesce(game_id RLIKE '^[0-9]{10}$'
      AND team_id RLIKE '^[0-9]+$'
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND game_date IS NOT NULL, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(team_id AS BIGINT) BETWEEN 1610612737 AND 1610612766, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT valid_result EXPECT (
      coalesce(wl IN ('W','L'), true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT counting_stats_plausible EXPECT (
      coalesce(pts BETWEEN 0 AND 200, true)
      AND coalesce(reb BETWEEN 0 AND 120, true)
      AND coalesce(ast BETWEEN 0 AND 60, true)
      AND coalesce(tov BETWEEN 0 AND 50, true)
      AND coalesce(pf BETWEEN 0 AND 60, true)
      AND coalesce(stl BETWEEN 0 AND 30, true)
      AND coalesce(blk BETWEEN 0 AND 30, true)
      AND coalesce(fga BETWEEN 0 AND 150, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT makes_not_over_attempts EXPECT (
      coalesce(fgm <= fga, true)
      AND coalesce(fg3m <= fg3a, true)
      AND coalesce(ftm <= fta, true)
      AND coalesce(fg3m <= fgm, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT rebounds_sum_to_total EXPECT (
      coalesce(oreb + dreb = reb, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT points_match_shot_chart EXPECT (
      coalesce(pts = 2 * fgm + fg3m + ftm, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT percentages_in_range EXPECT (
      coalesce(fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(fg3_pct BETWEEN 0 AND 1, true)
      AND coalesce(ft_pct BETWEEN 0 AND 1, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT shooting_pct_matches_counts EXPECT (
      coalesce(fga = 0 OR abs(fg_pct - fgm / CAST(fga AS DOUBLE)) <= 0.002, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT advanced_ratings_plausible EXPECT (
      coalesce(off_rating BETWEEN 50 AND 200, true)
      AND coalesce(def_rating BETWEEN 50 AND 200, true)
      AND coalesce(net_rating BETWEEN -100 AND 100, true)
      AND coalesce(pace BETWEEN 50 AND 150, true)
      AND coalesce(poss BETWEEN 50 AND 150, true)
      AND coalesce(pie BETWEEN 0 AND 1, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT net_rating_is_off_minus_def EXPECT (
      coalesce(abs(net_rating - (off_rating - def_rating)) <= 0.2, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT advanced_shares_in_range EXPECT (
      coalesce(ast_pct BETWEEN 0 AND 1, true)
      AND coalesce(oreb_pct BETWEEN 0 AND 1, true)
      AND coalesce(dreb_pct BETWEEN 0 AND 1, true)
      AND coalesce(reb_pct BETWEEN 0 AND 1, true)
      AND coalesce(tm_tov_pct BETWEEN 0 AND 1, true)
      AND coalesce(ts_pct BETWEEN 0 AND 2, true)
  ) ON VIOLATION FAIL UPDATE
)
COMMENT 'Team x game boxscore: LeagueGameLog traditional + TeamGameLogs advanced. Newest snapshot per (game, team). One row per game x team. Staged, validated by publish_gate.'
AS
WITH team_trad_b AS (
  SELECT *
  FROM nba.bronze.team_trad
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY GAME_ID, TEAM_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
),
team_adv_b AS (
  SELECT *
  FROM nba.bronze.team_adv
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY GAME_ID, TEAM_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
)
SELECT
  COALESCE(t.GAME_ID, a.GAME_ID)                                        AS game_id,
  COALESCE(t.TEAM_ID, a.TEAM_ID)                                        AS team_id,
  nba.silver.season_label(
    2000 + TRY_CAST(substring(COALESCE(t.GAME_ID, a.GAME_ID), 4, 2) AS INT)
  )                                                                     AS season,
  TRY_CAST(COALESCE(t.GAME_DATE, a.GAME_DATE) AS DATE)                  AS game_date,
  COALESCE(t.MATCHUP, a.MATCHUP) LIKE '%vs.%'                           AS is_home,
  COALESCE(t.WL, a.WL)                                                  AS wl,
  TRY_CAST(t.FGM AS INT)                                                AS fgm,
  TRY_CAST(t.FGA AS INT)                                                AS fga,
  TRY_CAST(t.FG_PCT AS DOUBLE)                                          AS fg_pct,
  TRY_CAST(t.FG3M AS INT)                                               AS fg3m,
  TRY_CAST(t.FG3A AS INT)                                               AS fg3a,
  TRY_CAST(t.FG3_PCT AS DOUBLE)                                         AS fg3_pct,
  TRY_CAST(t.FTM AS INT)                                                AS ftm,
  TRY_CAST(t.FTA AS INT)                                                AS fta,
  TRY_CAST(t.FT_PCT AS DOUBLE)                                          AS ft_pct,
  TRY_CAST(t.OREB AS INT)                                               AS oreb,
  TRY_CAST(t.DREB AS INT)                                               AS dreb,
  TRY_CAST(t.REB AS INT)                                                AS reb,
  TRY_CAST(t.AST AS INT)                                                AS ast,
  TRY_CAST(t.STL AS INT)                                                AS stl,
  TRY_CAST(t.BLK AS INT)                                                AS blk,
  TRY_CAST(t.TOV AS INT)                                                AS tov,
  TRY_CAST(t.PF AS INT)                                                 AS pf,
  TRY_CAST(t.PTS AS INT)                                                AS pts,
  TRY_CAST(t.PLUS_MINUS AS INT)                                         AS plus_minus,
  TRY_CAST(a.OFF_RATING AS DOUBLE)                                      AS off_rating,
  TRY_CAST(a.DEF_RATING AS DOUBLE)                                      AS def_rating,
  TRY_CAST(a.NET_RATING AS DOUBLE)                                      AS net_rating,
  TRY_CAST(a.AST_PCT AS DOUBLE)                                         AS ast_pct,
  TRY_CAST(a.AST_TO AS DOUBLE)                                          AS ast_to,
  TRY_CAST(a.AST_RATIO AS DOUBLE)                                       AS ast_ratio,
  TRY_CAST(a.OREB_PCT AS DOUBLE)                                        AS oreb_pct,
  TRY_CAST(a.DREB_PCT AS DOUBLE)                                        AS dreb_pct,
  TRY_CAST(a.REB_PCT AS DOUBLE)                                         AS reb_pct,
  TRY_CAST(a.TM_TOV_PCT AS DOUBLE)                                      AS tm_tov_pct,
  TRY_CAST(a.TS_PCT AS DOUBLE)                                          AS ts_pct,
  TRY_CAST(a.PACE AS DOUBLE)                                            AS pace,
  TRY_CAST(a.PACE_PER40 AS DOUBLE)                                      AS pace_per40,
  TRY_CAST(a.POSS AS INT)                                               AS poss,
  TRY_CAST(a.PIE AS DOUBLE)                                             AS pie,
  (a.GAME_ID IS NOT NULL)                                               AS advanced_available,
  greatest(TRY_CAST(t.updated_at_utc AS TIMESTAMP),
           TRY_CAST(a.updated_at_utc AS TIMESTAMP))                     AS updated_at_utc,
  current_timestamp()                                                   AS silver_loaded_at
FROM team_trad_b t
FULL OUTER JOIN team_adv_b a
  ON t.GAME_ID = a.GAME_ID
 AND t.TEAM_ID = a.TEAM_ID;


-- Player Boxscores;

-- player_boxscores (staged)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.player_boxscores_staged (
  game_id            STRING,
  player_id          STRING,
  season             STRING,
  team_id            STRING,
  game_date          DATE,
  is_home            BOOLEAN,
  wl                 STRING,
  minutes            INT,
  fgm                INT,
  fga                INT,
  fg_pct             DOUBLE,
  fg3m               INT,
  fg3a               INT,
  fg3_pct            DOUBLE,
  ftm                INT,
  fta                INT,
  ft_pct             DOUBLE,
  oreb               INT,
  dreb               INT,
  reb                INT,
  ast                INT,
  stl                INT,
  blk                INT,
  tov                INT,
  pf                 INT,
  pts                INT,
  plus_minus         INT,
  off_rating         DOUBLE,
  def_rating         DOUBLE,
  net_rating         DOUBLE,
  ast_pct            DOUBLE,
  ast_to             DOUBLE,
  ast_ratio          DOUBLE,
  oreb_pct           DOUBLE,
  dreb_pct           DOUBLE,
  reb_pct            DOUBLE,
  tm_tov_pct         DOUBLE,
  efg_pct            DOUBLE,
  ts_pct             DOUBLE,
  usg_pct            DOUBLE,
  pace               DOUBLE,
  pace_per40         DOUBLE,
  pie                DOUBLE,
  poss               INT,
  fgm_pg             DOUBLE,
  fga_pg             DOUBLE,
  advanced_available BOOLEAN,
  updated_at_utc     TIMESTAMP,
  silver_loaded_at   TIMESTAMP,
  CONSTRAINT valid_keys EXPECT (
      coalesce(game_id RLIKE '^[0-9]{10}$'
      AND player_id RLIKE '^[0-9]+$'
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND game_date IS NOT NULL, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(team_id AS BIGINT) BETWEEN 1610612737 AND 1610612766, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT valid_result EXPECT (
      coalesce(wl IN ('W','L'), true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT minutes_plausible EXPECT (
      coalesce(minutes BETWEEN 0 AND 70, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT counting_stats_plausible EXPECT (
      coalesce(pts BETWEEN 0 AND 105, true)
      AND coalesce(reb BETWEEN 0 AND 60, true)
      AND coalesce(ast BETWEEN 0 AND 35, true)
      AND coalesce(tov BETWEEN 0 AND 20, true)
      AND coalesce(pf BETWEEN 0 AND 6, true)
      AND coalesce(stl BETWEEN 0 AND 15, true)
      AND coalesce(blk BETWEEN 0 AND 20, true)
      AND coalesce(fga BETWEEN 0 AND 70, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT makes_not_over_attempts EXPECT (
      coalesce(fgm <= fga, true)
      AND coalesce(fg3m <= fg3a, true)
      AND coalesce(ftm <= fta, true)
      AND coalesce(fg3m <= fgm, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT rebounds_sum_to_total EXPECT (
      coalesce(oreb + dreb = reb, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT points_match_shot_chart EXPECT (
      coalesce(pts = 2 * fgm + fg3m + ftm, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT percentages_in_range EXPECT (
      coalesce(fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(fg3_pct BETWEEN 0 AND 1, true)
      AND coalesce(ft_pct BETWEEN 0 AND 1, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT shooting_pct_matches_counts EXPECT (
      coalesce(fga = 0 OR abs(fg_pct - fgm / CAST(fga AS DOUBLE)) <= 0.002, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT advanced_shares_in_range EXPECT (
      coalesce(ast_pct BETWEEN 0 AND 1, true)
      AND coalesce(oreb_pct BETWEEN 0 AND 1, true)
      AND coalesce(dreb_pct BETWEEN 0 AND 1, true)
      AND coalesce(reb_pct BETWEEN 0 AND 1, true)
      AND coalesce(tm_tov_pct BETWEEN 0 AND 1, true)
      AND coalesce(usg_pct BETWEEN 0 AND 1, true)
      AND coalesce(efg_pct BETWEEN 0 AND 2, true)
      AND coalesce(ts_pct BETWEEN 0 AND 2, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT single_game_rates_not_absurd EXPECT (
      coalesce(off_rating BETWEEN 0 AND 400, true)
      AND coalesce(def_rating BETWEEN 0 AND 400, true)
      AND coalesce(pace BETWEEN 0 AND 2000, true)
      AND coalesce(pie BETWEEN -5 AND 5, true)
      AND coalesce(poss BETWEEN 0 AND 150, true)
  ) ON VIOLATION FAIL UPDATE
)
COMMENT 'Player x game boxscore: LeagueGameLog traditional + PlayerGameLogs advanced. Newest snapshot per (game, player). One row per player x game. Staged, validated by publish_gate.'
AS
WITH player_trad_b AS (
  SELECT *
  FROM nba.bronze.player_trad
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY GAME_ID, PLAYER_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
),
player_adv_b AS (
  SELECT *
  FROM nba.bronze.player_adv
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY GAME_ID, PLAYER_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
)
SELECT
  COALESCE(t.GAME_ID, a.GAME_ID)                                        AS game_id,
  COALESCE(t.PLAYER_ID, a.PLAYER_ID)                                    AS player_id,
  nba.silver.season_label(
    2000 + TRY_CAST(substring(COALESCE(t.GAME_ID, a.GAME_ID), 4, 2) AS INT)
  )                                                                     AS season,
  COALESCE(t.TEAM_ID, a.TEAM_ID)                                        AS team_id,
  TRY_CAST(COALESCE(t.GAME_DATE, a.GAME_DATE) AS DATE)                  AS game_date,
  COALESCE(t.MATCHUP, a.MATCHUP) LIKE '%vs.%'                           AS is_home,
  COALESCE(t.WL, a.WL)                                                  AS wl,
  TRY_CAST(COALESCE(t.MIN, a.MIN) AS INT)                               AS minutes,
  TRY_CAST(COALESCE(t.FGM, a.FGM) AS INT)                               AS fgm,
  TRY_CAST(COALESCE(t.FGA, a.FGA) AS INT)                               AS fga,
  TRY_CAST(COALESCE(t.FG_PCT, a.FG_PCT) AS DOUBLE)                      AS fg_pct,
  TRY_CAST(t.FG3M AS INT)                                               AS fg3m,
  TRY_CAST(t.FG3A AS INT)                                               AS fg3a,
  TRY_CAST(t.FG3_PCT AS DOUBLE)                                         AS fg3_pct,
  TRY_CAST(t.FTM AS INT)                                                AS ftm,
  TRY_CAST(t.FTA AS INT)                                                AS fta,
  TRY_CAST(t.FT_PCT AS DOUBLE)                                          AS ft_pct,
  TRY_CAST(t.OREB AS INT)                                               AS oreb,
  TRY_CAST(t.DREB AS INT)                                               AS dreb,
  TRY_CAST(t.REB AS INT)                                                AS reb,
  TRY_CAST(t.AST AS INT)                                                AS ast,
  TRY_CAST(t.STL AS INT)                                                AS stl,
  TRY_CAST(t.BLK AS INT)                                                AS blk,
  TRY_CAST(t.TOV AS INT)                                                AS tov,
  TRY_CAST(t.PF AS INT)                                                 AS pf,
  TRY_CAST(t.PTS AS INT)                                                AS pts,
  TRY_CAST(t.PLUS_MINUS AS INT)                                         AS plus_minus,
  TRY_CAST(a.OFF_RATING AS DOUBLE)                                      AS off_rating,
  TRY_CAST(a.DEF_RATING AS DOUBLE)                                      AS def_rating,
  TRY_CAST(a.NET_RATING AS DOUBLE)                                      AS net_rating,
  TRY_CAST(a.AST_PCT AS DOUBLE)                                         AS ast_pct,
  TRY_CAST(a.AST_TO AS DOUBLE)                                          AS ast_to,
  TRY_CAST(a.AST_RATIO AS DOUBLE)                                       AS ast_ratio,
  TRY_CAST(a.OREB_PCT AS DOUBLE)                                        AS oreb_pct,
  TRY_CAST(a.DREB_PCT AS DOUBLE)                                        AS dreb_pct,
  TRY_CAST(a.REB_PCT AS DOUBLE)                                         AS reb_pct,
  TRY_CAST(a.TM_TOV_PCT AS DOUBLE)                                      AS tm_tov_pct,
  TRY_CAST(a.EFG_PCT AS DOUBLE)                                         AS efg_pct,
  TRY_CAST(a.TS_PCT AS DOUBLE)                                          AS ts_pct,
  TRY_CAST(a.USG_PCT AS DOUBLE)                                         AS usg_pct,
  TRY_CAST(a.PACE AS DOUBLE)                                            AS pace,
  TRY_CAST(a.PACE_PER40 AS DOUBLE)                                      AS pace_per40,
  TRY_CAST(a.PIE AS DOUBLE)                                             AS pie,
  TRY_CAST(a.POSS AS INT)                                               AS poss,
  TRY_CAST(a.FGM_PG AS DOUBLE)                                          AS fgm_pg,
  TRY_CAST(a.FGA_PG AS DOUBLE)                                          AS fga_pg,
  (a.GAME_ID IS NOT NULL)                                               AS advanced_available,
  greatest(TRY_CAST(t.updated_at_utc AS TIMESTAMP),
           TRY_CAST(a.updated_at_utc AS TIMESTAMP))                     AS updated_at_utc,
  current_timestamp()                                                   AS silver_loaded_at
FROM player_trad_b t
FULL OUTER JOIN player_adv_b a
  ON t.GAME_ID   = a.GAME_ID
 AND t.PLAYER_ID = a.PLAYER_ID;


-- Situation Specific Win Stats;

-- win_stats (staged)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.win_stats_staged (
  season                   STRING,
  team_id                  STRING,
  scored_100_wins          INT,
  scored_100_losses        INT,
  opp_scored_100_wins      INT,
  opp_scored_100_losses    INT,
  margin_3_or_less_wins    INT,
  margin_3_or_less_losses  INT,
  margin_10_or_more_wins   INT,
  margin_10_or_more_losses INT,
  led_fg_pct_wins          INT,
  led_fg_pct_losses        INT,
  led_reb_wins             INT,
  led_reb_losses           INT,
  fewer_turnovers_wins     INT,
  fewer_turnovers_losses   INT,
  updated_at_utc           TIMESTAMP,
  silver_loaded_at         TIMESTAMP,
  CONSTRAINT valid_keys EXPECT (
      coalesce(season RLIKE '^[0-9]{4}-[0-9]{2}$' AND team_id RLIKE '^[0-9]+$', false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(team_id AS BIGINT) BETWEEN 1610612737 AND 1610612766, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT split_records_non_negative EXPECT (
      coalesce(scored_100_wins >= 0, true)
      AND coalesce(scored_100_losses >= 0, true)
      AND coalesce(opp_scored_100_wins >= 0, true)
      AND coalesce(opp_scored_100_losses >= 0, true)
      AND coalesce(margin_3_or_less_wins >= 0, true)
      AND coalesce(margin_3_or_less_losses >= 0, true)
      AND coalesce(margin_10_or_more_wins >= 0, true)
      AND coalesce(margin_10_or_more_losses >= 0, true)
      AND coalesce(led_fg_pct_wins >= 0, true)
      AND coalesce(led_fg_pct_losses >= 0, true)
      AND coalesce(led_reb_wins >= 0, true)
      AND coalesce(led_reb_losses >= 0, true)
      AND coalesce(fewer_turnovers_wins >= 0, true)
      AND coalesce(fewer_turnovers_losses >= 0, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT split_records_within_season EXPECT (
      coalesce(scored_100_wins + scored_100_losses <= 82, true)
      AND coalesce(opp_scored_100_wins + opp_scored_100_losses <= 82, true)
      AND coalesce(margin_3_or_less_wins + margin_3_or_less_losses <= 82, true)
      AND coalesce(margin_10_or_more_wins + margin_10_or_more_losses <= 82, true)
      AND coalesce(led_fg_pct_wins + led_fg_pct_losses <= 82, true)
      AND coalesce(led_reb_wins + led_reb_losses <= 82, true)
      AND coalesce(fewer_turnovers_wins + fewer_turnovers_losses <= 82, true)
  ) ON VIOLATION FAIL UPDATE
)
COMMENT 'Team x season. Season-to-date W-L record within each situational split. 30 rows per season. Staged, validated by publish_gate.'
AS
WITH standings_b AS (
  SELECT *
  FROM nba.bronze.standings
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY SeasonID, TeamID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
)
SELECT
  nba.silver.season_label(TRY_CAST(substring(s.SeasonID, 2, 4) AS INT))  AS season,
  s.TeamID                                                               AS team_id,
  TRY_CAST(split_part(s.Score100PTS, '-', 1) AS INT)                     AS scored_100_wins,
  TRY_CAST(split_part(s.Score100PTS, '-', 2) AS INT)                     AS scored_100_losses,
  TRY_CAST(split_part(s.OppScore100PTS, '-', 1) AS INT)                  AS opp_scored_100_wins,
  TRY_CAST(split_part(s.OppScore100PTS, '-', 2) AS INT)                  AS opp_scored_100_losses,
  TRY_CAST(split_part(s.ThreePTSOrLess, '-', 1) AS INT)                  AS margin_3_or_less_wins,
  TRY_CAST(split_part(s.ThreePTSOrLess, '-', 2) AS INT)                  AS margin_3_or_less_losses,
  TRY_CAST(split_part(s.TenPTSOrMore, '-', 1) AS INT)                    AS margin_10_or_more_wins,
  TRY_CAST(split_part(s.TenPTSOrMore, '-', 2) AS INT)                    AS margin_10_or_more_losses,
  TRY_CAST(split_part(s.LeadInFGPCT, '-', 1) AS INT)                     AS led_fg_pct_wins,
  TRY_CAST(split_part(s.LeadInFGPCT, '-', 2) AS INT)                     AS led_fg_pct_losses,
  TRY_CAST(split_part(s.LeadInReb, '-', 1) AS INT)                       AS led_reb_wins,
  TRY_CAST(split_part(s.LeadInReb, '-', 2) AS INT)                       AS led_reb_losses,
  TRY_CAST(split_part(s.FewerTurnovers, '-', 1) AS INT)                  AS fewer_turnovers_wins,
  TRY_CAST(split_part(s.FewerTurnovers, '-', 2) AS INT)                  AS fewer_turnovers_losses,
  TRY_CAST(s.updated_at_utc AS TIMESTAMP)                                AS updated_at_utc,
  current_timestamp()                                                    AS silver_loaded_at
FROM standings_b s;


-- Team Season Stats;

-- team_season_stats (staged)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.team_season_stats_staged (
  season                   STRING,
  team_id                  STRING,
  restricted_area_fgm      INT,
  restricted_area_fga      INT,
  restricted_area_fg_pct   DOUBLE,
  paint_non_ra_fgm         INT,
  paint_non_ra_fga         INT,
  paint_non_ra_fg_pct      DOUBLE,
  mid_range_fgm            INT,
  mid_range_fga            INT,
  mid_range_fg_pct         DOUBLE,
  left_corner_3_fgm        INT,
  left_corner_3_fga        INT,
  left_corner_3_fg_pct     DOUBLE,
  right_corner_3_fgm       INT,
  right_corner_3_fga       INT,
  right_corner_3_fg_pct    DOUBLE,
  above_the_break_3_fgm    INT,
  above_the_break_3_fga    INT,
  above_the_break_3_fg_pct DOUBLE,
  corner_3_fgm             INT,
  corner_3_fga             INT,
  corner_3_fg_pct          DOUBLE,
  games_played             INT,
  d_fgm                    INT,
  d_fga                    INT,
  d_fg_pct                 DOUBLE,
  normal_fg_pct            DOUBLE,
  d_shooting_diff          DOUBLE,
  w_clutch                 INT,
  l_clutch                 INT,
  fgm_clutch               INT,
  fga_clutch               INT,
  fg_pct_clutch            DOUBLE,
  fg3m_clutch              INT,
  fg3a_clutch              INT,
  fg3_pct_clutch           DOUBLE,
  ftm_clutch               INT,
  fta_clutch               INT,
  ft_pct_clutch            DOUBLE,
  oreb_clutch              INT,
  dreb_clutch              INT,
  reb_clutch               INT,
  ast_clutch               INT,
  tov_clutch               INT,
  stl_clutch               INT,
  blk_clutch               INT,
  blka_clutch              INT,
  pf_clutch                INT,
  pfd_clutch               INT,
  pts_clutch               INT,
  plus_minus_clutch        INT,
  fga_frequency_opp        DOUBLE,
  fgm_opp                  INT,
  fga_opp                  INT,
  fg_pct_opp               DOUBLE,
  efg_pct_opp              DOUBLE,
  fg2a_frequency_opp       DOUBLE,
  fg2m_opp                 INT,
  fg2a_opp                 INT,
  fg2_pct_opp              DOUBLE,
  fg3a_frequency_opp       DOUBLE,
  fg3m_opp                 INT,
  fg3a_opp                 INT,
  fg3_pct_opp              DOUBLE,
  updated_at_utc           TIMESTAMP,
  silver_loaded_at         TIMESTAMP,
  CONSTRAINT valid_keys EXPECT (
      coalesce(season RLIKE '^[0-9]{4}-[0-9]{2}$' AND team_id RLIKE '^[0-9]+$', false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(team_id AS BIGINT) BETWEEN 1610612737 AND 1610612766, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT games_played_plausible EXPECT (
      coalesce(games_played BETWEEN 0 AND 82, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT zone_makes_not_over_attempts EXPECT (
      coalesce(restricted_area_fgm <= restricted_area_fga, true)
      AND coalesce(paint_non_ra_fgm <= paint_non_ra_fga, true)
      AND coalesce(mid_range_fgm <= mid_range_fga, true)
      AND coalesce(left_corner_3_fgm <= left_corner_3_fga, true)
      AND coalesce(right_corner_3_fgm <= right_corner_3_fga, true)
      AND coalesce(above_the_break_3_fgm <= above_the_break_3_fga, true)
      AND coalesce(corner_3_fgm <= corner_3_fga, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT zone_percentages_in_range EXPECT (
      coalesce(restricted_area_fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(paint_non_ra_fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(mid_range_fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(left_corner_3_fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(right_corner_3_fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(above_the_break_3_fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(corner_3_fg_pct BETWEEN 0 AND 1, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT corner_threes_sum_to_total EXPECT (
      coalesce(left_corner_3_fgm + right_corner_3_fgm = corner_3_fgm, true)
      AND coalesce(left_corner_3_fga + right_corner_3_fga = corner_3_fga, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT defended_shooting_consistent EXPECT (
      coalesce(d_fgm <= d_fga, true)
      AND coalesce(d_fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(normal_fg_pct BETWEEN 0 AND 1, true)
      AND coalesce(abs(d_shooting_diff - (d_fg_pct - normal_fg_pct)) <= 0.002, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT clutch_record_within_games EXPECT (
      coalesce(w_clutch >= 0, true)
      AND coalesce(l_clutch >= 0, true)
      AND coalesce(w_clutch + l_clutch <= games_played, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT clutch_identities EXPECT (
      coalesce(fgm_clutch <= fga_clutch, true)
      AND coalesce(fg3m_clutch <= fg3a_clutch, true)
      AND coalesce(ftm_clutch <= fta_clutch, true)
      AND coalesce(fg3m_clutch <= fgm_clutch, true)
      AND coalesce(oreb_clutch + dreb_clutch = reb_clutch, true)
      AND coalesce(pts_clutch = 2 * fgm_clutch + fg3m_clutch + ftm_clutch, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT clutch_percentages_in_range EXPECT (
      coalesce(fg_pct_clutch BETWEEN 0 AND 1, true)
      AND coalesce(fg3_pct_clutch BETWEEN 0 AND 1, true)
      AND coalesce(ft_pct_clutch BETWEEN 0 AND 1, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT opp_twos_plus_threes_equal_total EXPECT (
      coalesce(fg2m_opp + fg3m_opp = fgm_opp, true)
      AND coalesce(fg2a_opp + fg3a_opp = fga_opp, true)
      AND coalesce(fgm_opp <= fga_opp, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT opp_frequencies_sum_to_one EXPECT (
      coalesce(abs(fg2a_frequency_opp + fg3a_frequency_opp - 1.0) <= 0.01, true)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT opp_percentages_in_range EXPECT (
      coalesce(fg_pct_opp BETWEEN 0 AND 1, true)
      AND coalesce(fg2_pct_opp BETWEEN 0 AND 1, true)
      AND coalesce(fg3_pct_opp BETWEEN 0 AND 1, true)
      AND coalesce(efg_pct_opp BETWEEN 0 AND 2, true)
  ) ON VIOLATION FAIL UPDATE
)
COMMENT 'Team x season profile: shot locations, defended shooting, clutch, opponent shot mix. Season-to-date, 30 rows per season. Not game grain -- aggregate a game-grain fact to (season, team_id) before joining, or it fans out. Staged, validated by publish_gate.'
AS
WITH shot_loc_b AS (
  SELECT *
  FROM nba.bronze.team_shot_loc
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY season, TEAM_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
),
pt_defend_b AS (
  SELECT *
  FROM nba.bronze.team_pt_defend
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY season, TEAM_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
),
clutch_b AS (
  SELECT *
  FROM nba.bronze.team_clutch
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY season, TEAM_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
),
opp_shot_b AS (
  SELECT *
  FROM nba.bronze.opp_pt_shot
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY season, TEAM_ID
    ORDER BY TRY_CAST(updated_at_utc AS TIMESTAMP) DESC NULLS LAST,
             TRY_CAST(bronze_loaded_at AS TIMESTAMP) DESC NULLS LAST
  ) = 1
)
SELECT
  CAST(s.season AS STRING)                                       AS season,
  s.TEAM_ID                                                      AS team_id,
  TRY_CAST(s.Restricted_Area_FGM AS INT)                         AS restricted_area_fgm,
  TRY_CAST(s.Restricted_Area_FGA AS INT)                         AS restricted_area_fga,
  TRY_CAST(s.Restricted_Area_FG_PCT AS DOUBLE)                   AS restricted_area_fg_pct,
  TRY_CAST(s.In_The_Paint_Non_RA_FGM AS INT)                     AS paint_non_ra_fgm,
  TRY_CAST(s.In_The_Paint_Non_RA_FGA AS INT)                     AS paint_non_ra_fga,
  TRY_CAST(s.In_The_Paint_Non_RA_FG_PCT AS DOUBLE)               AS paint_non_ra_fg_pct,
  TRY_CAST(s.Mid_Range_FGM AS INT)                               AS mid_range_fgm,
  TRY_CAST(s.Mid_Range_FGA AS INT)                               AS mid_range_fga,
  TRY_CAST(s.Mid_Range_FG_PCT AS DOUBLE)                         AS mid_range_fg_pct,
  TRY_CAST(s.Left_Corner_3_FGM AS INT)                           AS left_corner_3_fgm,
  TRY_CAST(s.Left_Corner_3_FGA AS INT)                           AS left_corner_3_fga,
  TRY_CAST(s.Left_Corner_3_FG_PCT AS DOUBLE)                     AS left_corner_3_fg_pct,
  TRY_CAST(s.Right_Corner_3_FGM AS INT)                          AS right_corner_3_fgm,
  TRY_CAST(s.Right_Corner_3_FGA AS INT)                          AS right_corner_3_fga,
  TRY_CAST(s.Right_Corner_3_FG_PCT AS DOUBLE)                    AS right_corner_3_fg_pct,
  TRY_CAST(s.Above_the_Break_3_FGM AS INT)                       AS above_the_break_3_fgm,
  TRY_CAST(s.Above_the_Break_3_FGA AS INT)                       AS above_the_break_3_fga,
  TRY_CAST(s.Above_the_Break_3_FG_PCT AS DOUBLE)                 AS above_the_break_3_fg_pct,
  TRY_CAST(s.Corner_3_FGM AS INT)                                AS corner_3_fgm,
  TRY_CAST(s.Corner_3_FGA AS INT)                                AS corner_3_fga,
  TRY_CAST(s.Corner_3_FG_PCT AS DOUBLE)                          AS corner_3_fg_pct,
  TRY_CAST(d.G AS INT)                                           AS games_played,
  TRY_CAST(d.D_FGM AS INT)                                       AS d_fgm,
  TRY_CAST(d.D_FGA AS INT)                                       AS d_fga,
  TRY_CAST(d.D_FG_PCT AS DOUBLE)                                 AS d_fg_pct,
  TRY_CAST(d.NORMAL_FG_PCT AS DOUBLE)                            AS normal_fg_pct,
  TRY_CAST(d.PCT_PLUSMINUS AS DOUBLE)                            AS d_shooting_diff,
  TRY_CAST(c.W AS INT)                                           AS w_clutch,
  TRY_CAST(c.L AS INT)                                           AS l_clutch,
  TRY_CAST(c.FGM AS INT)                                         AS fgm_clutch,
  TRY_CAST(c.FGA AS INT)                                         AS fga_clutch,
  TRY_CAST(c.FG_PCT AS DOUBLE)                                   AS fg_pct_clutch,
  TRY_CAST(c.FG3M AS INT)                                        AS fg3m_clutch,
  TRY_CAST(c.FG3A AS INT)                                        AS fg3a_clutch,
  TRY_CAST(c.FG3_PCT AS DOUBLE)                                  AS fg3_pct_clutch,
  TRY_CAST(c.FTM AS INT)                                         AS ftm_clutch,
  TRY_CAST(c.FTA AS INT)                                         AS fta_clutch,
  TRY_CAST(c.FT_PCT AS DOUBLE)                                   AS ft_pct_clutch,
  TRY_CAST(c.OREB AS INT)                                        AS oreb_clutch,
  TRY_CAST(c.DREB AS INT)                                        AS dreb_clutch,
  TRY_CAST(c.REB AS INT)                                         AS reb_clutch,
  TRY_CAST(c.AST AS INT)                                         AS ast_clutch,
  TRY_CAST(TRY_CAST(c.TOV AS DOUBLE) AS INT)                     AS tov_clutch,
  TRY_CAST(c.STL AS INT)                                         AS stl_clutch,
  TRY_CAST(c.BLK AS INT)                                         AS blk_clutch,
  TRY_CAST(c.BLKA AS INT)                                        AS blka_clutch,
  TRY_CAST(c.PF AS INT)                                          AS pf_clutch,
  TRY_CAST(c.PFD AS INT)                                         AS pfd_clutch,
  TRY_CAST(c.PTS AS INT)                                         AS pts_clutch,
  TRY_CAST(TRY_CAST(c.PLUS_MINUS AS DOUBLE) AS INT)              AS plus_minus_clutch,
  TRY_CAST(o.FGA_FREQUENCY AS DOUBLE)                            AS fga_frequency_opp,
  TRY_CAST(o.FGM AS INT)                                         AS fgm_opp,
  TRY_CAST(o.FGA AS INT)                                         AS fga_opp,
  TRY_CAST(o.FG_PCT AS DOUBLE)                                   AS fg_pct_opp,
  TRY_CAST(o.EFG_PCT AS DOUBLE)                                  AS efg_pct_opp,
  TRY_CAST(o.FG2A_FREQUENCY AS DOUBLE)                           AS fg2a_frequency_opp,
  TRY_CAST(o.FG2M AS INT)                                        AS fg2m_opp,
  TRY_CAST(o.FG2A AS INT)                                        AS fg2a_opp,
  TRY_CAST(o.FG2_PCT AS DOUBLE)                                  AS fg2_pct_opp,
  TRY_CAST(o.FG3A_FREQUENCY AS DOUBLE)                           AS fg3a_frequency_opp,
  TRY_CAST(o.FG3M AS INT)                                        AS fg3m_opp,
  TRY_CAST(o.FG3A AS INT)                                        AS fg3a_opp,
  TRY_CAST(o.FG3_PCT AS DOUBLE)                                  AS fg3_pct_opp,
  greatest(TRY_CAST(s.updated_at_utc AS TIMESTAMP),
           TRY_CAST(d.updated_at_utc AS TIMESTAMP),
           TRY_CAST(c.updated_at_utc AS TIMESTAMP),
           TRY_CAST(o.updated_at_utc AS TIMESTAMP))              AS updated_at_utc,
  current_timestamp()                                            AS silver_loaded_at
FROM shot_loc_b s
LEFT JOIN pt_defend_b d ON s.season = d.season AND s.TEAM_ID = d.TEAM_ID
LEFT JOIN clutch_b    c ON s.season = c.season AND s.TEAM_ID = c.TEAM_ID
LEFT JOIN opp_shot_b  o ON s.season = o.season AND s.TEAM_ID = o.TEAM_ID;

-- publish_gate

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.publish_gate (
  checked_at                   TIMESTAMP,
  games_without_two_team_rows  BIGINT,
  dup_game_keys                BIGINT,
  dup_team_boxscore_keys       BIGINT,
  dup_player_boxscore_keys     BIGINT,
  dup_team_description_keys    BIGINT,
  dup_player_index_keys        BIGINT,
  dup_win_stats_keys           BIGINT,
  dup_team_season_stats_keys   BIGINT,
  seasons_not_thirty_teams     BIGINT,
  orphan_boxscore_games        BIGINT,
  orphan_boxscore_teams        BIGINT,
  team_pie_not_summing_to_one  BIGINT,
  game_date_skew_days          INT,
  empty_staged_tables          INT,
  CONSTRAINT grain_is_intact EXPECT (
      coalesce(games_without_two_team_rows = 0
      AND dup_game_keys = 0 AND dup_team_boxscore_keys = 0
      AND dup_player_boxscore_keys = 0 AND dup_team_description_keys = 0
      AND dup_player_index_keys = 0 AND dup_win_stats_keys = 0
      AND dup_team_season_stats_keys = 0, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT cardinality_is_right EXPECT (
      coalesce(seasons_not_thirty_teams = 0, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT referential_integrity EXPECT (
      coalesce(orphan_boxscore_games = 0 AND orphan_boxscore_teams = 0, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT team_pie_sums_to_one EXPECT (
      coalesce(team_pie_not_summing_to_one = 0, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT layers_in_step EXPECT (
      coalesce(game_date_skew_days <= 1, false)
  ) ON VIOLATION FAIL UPDATE,
  CONSTRAINT nothing_is_empty EXPECT (
      coalesce(empty_staged_tables = 0, false)
  ) ON VIOLATION FAIL UPDATE
)
COMMENT 'One row. Violation counts across every staged silver table. Publishing is gated on all of them being zero.'
AS
SELECT
  current_timestamp() AS checked_at,
  coalesce((SELECT count(*) FROM (SELECT game_id FROM nba.silver.team_boxscores_staged GROUP BY game_id HAVING count(*) <> 2)), 0) AS games_without_two_team_rows,
  coalesce((SELECT count(*) FROM (SELECT game_id FROM nba.silver.games_staged GROUP BY game_id HAVING count(*) > 1)), 0) AS dup_game_keys,
  coalesce((SELECT count(*) FROM (SELECT game_id, team_id FROM nba.silver.team_boxscores_staged GROUP BY game_id, team_id HAVING count(*) > 1)), 0) AS dup_team_boxscore_keys,
  coalesce((SELECT count(*) FROM (SELECT game_id, player_id FROM nba.silver.player_boxscores_staged GROUP BY game_id, player_id HAVING count(*) > 1)), 0) AS dup_player_boxscore_keys,
  coalesce((SELECT count(*) FROM (SELECT season, team_id FROM nba.silver.team_descriptions_staged GROUP BY season, team_id HAVING count(*) > 1)), 0) AS dup_team_description_keys,
  coalesce((SELECT count(*) FROM (SELECT season, player_id FROM nba.silver.player_index_staged GROUP BY season, player_id HAVING count(*) > 1)), 0) AS dup_player_index_keys,
  coalesce((SELECT count(*) FROM (SELECT season, team_id FROM nba.silver.win_stats_staged GROUP BY season, team_id HAVING count(*) > 1)), 0) AS dup_win_stats_keys,
  coalesce((SELECT count(*) FROM (SELECT season, team_id FROM nba.silver.team_season_stats_staged GROUP BY season, team_id HAVING count(*) > 1)), 0) AS dup_team_season_stats_keys,
  coalesce((SELECT count(*) FROM (SELECT season FROM nba.silver.team_descriptions_staged GROUP BY season HAVING count(*) <> 30)), 0)
    + coalesce((SELECT count(*) FROM (SELECT season FROM nba.silver.win_stats_staged GROUP BY season HAVING count(*) <> 30)), 0)
    + coalesce((SELECT count(*) FROM (SELECT season FROM nba.silver.team_season_stats_staged GROUP BY season HAVING count(*) <> 30)), 0)
    AS seasons_not_thirty_teams,
  coalesce((SELECT count(*) FROM nba.silver.team_boxscores_staged b LEFT ANTI JOIN nba.silver.games_staged g ON b.game_id = g.game_id), 0) AS orphan_boxscore_games,
  coalesce((SELECT count(*) FROM nba.silver.team_boxscores_staged b LEFT ANTI JOIN nba.silver.team_descriptions_staged d ON b.season = d.season AND b.team_id = d.team_id), 0) AS orphan_boxscore_teams,
  coalesce((SELECT count(*) FROM (SELECT game_id FROM nba.silver.team_boxscores_staged WHERE pie IS NOT NULL GROUP BY game_id HAVING abs(sum(pie) - 1.0) > 0.01)), 0) AS team_pie_not_summing_to_one,
  coalesce(greatest(
        abs(datediff((SELECT max(game_date) FROM nba.silver.games_staged),
                    (SELECT max(game_date) FROM nba.silver.team_boxscores_staged))),
        abs(datediff((SELECT max(game_date) FROM nba.silver.games_staged),
                    (SELECT max(game_date) FROM nba.silver.player_boxscores_staged)))), 0)
    AS game_date_skew_days,
  CASE WHEN (SELECT count(*) FROM nba.silver.team_descriptions_staged) = 0 THEN 1 ELSE 0 END
    + CASE WHEN (SELECT count(*) FROM nba.silver.games_staged) = 0 THEN 1 ELSE 0 END
    + CASE WHEN (SELECT count(*) FROM nba.silver.player_index_staged) = 0 THEN 1 ELSE 0 END
    + CASE WHEN (SELECT count(*) FROM nba.silver.team_boxscores_staged) = 0 THEN 1 ELSE 0 END
    + CASE WHEN (SELECT count(*) FROM nba.silver.player_boxscores_staged) = 0 THEN 1 ELSE 0 END
    + CASE WHEN (SELECT count(*) FROM nba.silver.win_stats_staged) = 0 THEN 1 ELSE 0 END
    + CASE WHEN (SELECT count(*) FROM nba.silver.team_season_stats_staged) = 0 THEN 1 ELSE 0 END
    AS empty_staged_tables;

-- team_descriptions (published)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.team_descriptions (
  season            STRING,
  team_id           STRING,
  team_city         STRING,
  team_name         STRING,
  team_abbreviation STRING,
  conference        STRING,
  division          STRING,
  updated_at_utc    TIMESTAMP,
  silver_loaded_at  TIMESTAMP,
  CONSTRAINT pk_team_descriptions PRIMARY KEY (season, team_id)
)
COMMENT 'Team dimension. One row per team per season.'
AS
SELECT
  s.season            AS season,
  s.team_id           AS team_id,
  s.team_city         AS team_city,
  s.team_name         AS team_name,
  s.team_abbreviation AS team_abbreviation,
  s.conference        AS conference,
  s.division          AS division,
  s.updated_at_utc    AS updated_at_utc,
  s.silver_loaded_at  AS silver_loaded_at
FROM nba.silver.team_descriptions_staged s
CROSS JOIN nba.silver.publish_gate g;

-- games (published)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.games (
  game_id          STRING,
  season           STRING,
  game_date        DATE,
  season_type      STRING,
  home_team_id     STRING,
  away_team_id     STRING,
  updated_at_utc   TIMESTAMP,
  silver_loaded_at TIMESTAMP,
  CONSTRAINT pk_games PRIMARY KEY (game_id)
)
COMMENT 'Game dimension. One row per game.'
AS
SELECT
  s.game_id          AS game_id,
  s.season           AS season,
  s.game_date        AS game_date,
  s.season_type      AS season_type,
  s.home_team_id     AS home_team_id,
  s.away_team_id     AS away_team_id,
  s.updated_at_utc   AS updated_at_utc,
  s.silver_loaded_at AS silver_loaded_at
FROM nba.silver.games_staged s
CROSS JOIN nba.silver.publish_gate g;

-- player_index (published)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.player_index (
  season            STRING,
  player_id         STRING,
  player_last_name  STRING,
  player_first_name STRING,
  player_name       STRING,
  team_id           STRING,
  jersey_number     STRING,
  position          STRING,
  height            STRING,
  weight            INT,
  college           STRING,
  country           STRING,
  draft_year        INT,
  draft_round       INT,
  draft_number      INT,
  roster_status     INT,
  from_year         INT,
  to_year           INT,
  updated_at_utc    TIMESTAMP,
  silver_loaded_at  TIMESTAMP,
  CONSTRAINT pk_player_index PRIMARY KEY (season, player_id),
  CONSTRAINT fk_player_index_team FOREIGN KEY (season, team_id)
    REFERENCES nba.silver.team_descriptions (season, team_id)
)
COMMENT 'Player dimension. One row per player per season.'
AS
SELECT
  s.season            AS season,
  s.player_id         AS player_id,
  s.player_last_name  AS player_last_name,
  s.player_first_name AS player_first_name,
  s.player_name       AS player_name,
  s.team_id           AS team_id,
  s.jersey_number     AS jersey_number,
  s.position          AS position,
  s.height            AS height,
  s.weight            AS weight,
  s.college           AS college,
  s.country           AS country,
  s.draft_year        AS draft_year,
  s.draft_round       AS draft_round,
  s.draft_number      AS draft_number,
  s.roster_status     AS roster_status,
  s.from_year         AS from_year,
  s.to_year           AS to_year,
  s.updated_at_utc    AS updated_at_utc,
  s.silver_loaded_at  AS silver_loaded_at
FROM nba.silver.player_index_staged s
CROSS JOIN nba.silver.publish_gate g;

-- team_boxscores (published)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.team_boxscores (
  game_id            STRING,
  team_id            STRING,
  season             STRING,
  game_date          DATE,
  is_home            BOOLEAN,
  wl                 STRING,
  fgm                INT,
  fga                INT,
  fg_pct             DOUBLE,
  fg3m               INT,
  fg3a               INT,
  fg3_pct            DOUBLE,
  ftm                INT,
  fta                INT,
  ft_pct             DOUBLE,
  oreb               INT,
  dreb               INT,
  reb                INT,
  ast                INT,
  stl                INT,
  blk                INT,
  tov                INT,
  pf                 INT,
  pts                INT,
  plus_minus         INT,
  off_rating         DOUBLE,
  def_rating         DOUBLE,
  net_rating         DOUBLE,
  ast_pct            DOUBLE,
  ast_to             DOUBLE,
  ast_ratio          DOUBLE,
  oreb_pct           DOUBLE,
  dreb_pct           DOUBLE,
  reb_pct            DOUBLE,
  tm_tov_pct         DOUBLE,
  ts_pct             DOUBLE,
  pace               DOUBLE,
  pace_per40         DOUBLE,
  poss               INT,
  pie                DOUBLE,
  advanced_available BOOLEAN,
  updated_at_utc     TIMESTAMP,
  silver_loaded_at   TIMESTAMP,
  CONSTRAINT pk_team_boxscores PRIMARY KEY (game_id, team_id),
  CONSTRAINT fk_team_boxscores_game FOREIGN KEY (game_id)
    REFERENCES nba.silver.games (game_id),
  CONSTRAINT fk_team_boxscores_team FOREIGN KEY (season, team_id)
    REFERENCES nba.silver.team_descriptions (season, team_id)
)
COMMENT 'Team x game boxscore: LeagueGameLog traditional + TeamGameLogs advanced. Newest snapshot per (game, team). One row per game x team.'
AS
SELECT
  s.game_id            AS game_id,
  s.team_id            AS team_id,
  s.season             AS season,
  s.game_date          AS game_date,
  s.is_home            AS is_home,
  s.wl                 AS wl,
  s.fgm                AS fgm,
  s.fga                AS fga,
  s.fg_pct             AS fg_pct,
  s.fg3m               AS fg3m,
  s.fg3a               AS fg3a,
  s.fg3_pct            AS fg3_pct,
  s.ftm                AS ftm,
  s.fta                AS fta,
  s.ft_pct             AS ft_pct,
  s.oreb               AS oreb,
  s.dreb               AS dreb,
  s.reb                AS reb,
  s.ast                AS ast,
  s.stl                AS stl,
  s.blk                AS blk,
  s.tov                AS tov,
  s.pf                 AS pf,
  s.pts                AS pts,
  s.plus_minus         AS plus_minus,
  s.off_rating         AS off_rating,
  s.def_rating         AS def_rating,
  s.net_rating         AS net_rating,
  s.ast_pct            AS ast_pct,
  s.ast_to             AS ast_to,
  s.ast_ratio          AS ast_ratio,
  s.oreb_pct           AS oreb_pct,
  s.dreb_pct           AS dreb_pct,
  s.reb_pct            AS reb_pct,
  s.tm_tov_pct         AS tm_tov_pct,
  s.ts_pct             AS ts_pct,
  s.pace               AS pace,
  s.pace_per40         AS pace_per40,
  s.poss               AS poss,
  s.pie                AS pie,
  s.advanced_available AS advanced_available,
  s.updated_at_utc     AS updated_at_utc,
  s.silver_loaded_at   AS silver_loaded_at
FROM nba.silver.team_boxscores_staged s
CROSS JOIN nba.silver.publish_gate g;

-- player_boxscores (published)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.player_boxscores (
  game_id            STRING,
  player_id          STRING,
  season             STRING,
  team_id            STRING,
  game_date          DATE,
  is_home            BOOLEAN,
  wl                 STRING,
  minutes            INT,
  fgm                INT,
  fga                INT,
  fg_pct             DOUBLE,
  fg3m               INT,
  fg3a               INT,
  fg3_pct            DOUBLE,
  ftm                INT,
  fta                INT,
  ft_pct             DOUBLE,
  oreb               INT,
  dreb               INT,
  reb                INT,
  ast                INT,
  stl                INT,
  blk                INT,
  tov                INT,
  pf                 INT,
  pts                INT,
  plus_minus         INT,
  off_rating         DOUBLE,
  def_rating         DOUBLE,
  net_rating         DOUBLE,
  ast_pct            DOUBLE,
  ast_to             DOUBLE,
  ast_ratio          DOUBLE,
  oreb_pct           DOUBLE,
  dreb_pct           DOUBLE,
  reb_pct            DOUBLE,
  tm_tov_pct         DOUBLE,
  efg_pct            DOUBLE,
  ts_pct             DOUBLE,
  usg_pct            DOUBLE,
  pace               DOUBLE,
  pace_per40         DOUBLE,
  pie                DOUBLE,
  poss               INT,
  fgm_pg             DOUBLE,
  fga_pg             DOUBLE,
  advanced_available BOOLEAN,
  updated_at_utc     TIMESTAMP,
  silver_loaded_at   TIMESTAMP,
  CONSTRAINT pk_player_boxscores PRIMARY KEY (game_id, player_id),
  CONSTRAINT fk_player_boxscores_game FOREIGN KEY (game_id)
    REFERENCES nba.silver.games (game_id),
  CONSTRAINT fk_player_boxscores_player FOREIGN KEY (season, player_id)
    REFERENCES nba.silver.player_index (season, player_id)
)
COMMENT 'Player x game boxscore: LeagueGameLog traditional + PlayerGameLogs advanced. Newest snapshot per (game, player). One row per player x game.'
AS
SELECT
  s.game_id            AS game_id,
  s.player_id          AS player_id,
  s.season             AS season,
  s.team_id            AS team_id,
  s.game_date          AS game_date,
  s.is_home            AS is_home,
  s.wl                 AS wl,
  s.minutes            AS minutes,
  s.fgm                AS fgm,
  s.fga                AS fga,
  s.fg_pct             AS fg_pct,
  s.fg3m               AS fg3m,
  s.fg3a               AS fg3a,
  s.fg3_pct            AS fg3_pct,
  s.ftm                AS ftm,
  s.fta                AS fta,
  s.ft_pct             AS ft_pct,
  s.oreb               AS oreb,
  s.dreb               AS dreb,
  s.reb                AS reb,
  s.ast                AS ast,
  s.stl                AS stl,
  s.blk                AS blk,
  s.tov                AS tov,
  s.pf                 AS pf,
  s.pts                AS pts,
  s.plus_minus         AS plus_minus,
  s.off_rating         AS off_rating,
  s.def_rating         AS def_rating,
  s.net_rating         AS net_rating,
  s.ast_pct            AS ast_pct,
  s.ast_to             AS ast_to,
  s.ast_ratio          AS ast_ratio,
  s.oreb_pct           AS oreb_pct,
  s.dreb_pct           AS dreb_pct,
  s.reb_pct            AS reb_pct,
  s.tm_tov_pct         AS tm_tov_pct,
  s.efg_pct            AS efg_pct,
  s.ts_pct             AS ts_pct,
  s.usg_pct            AS usg_pct,
  s.pace               AS pace,
  s.pace_per40         AS pace_per40,
  s.pie                AS pie,
  s.poss               AS poss,
  s.fgm_pg             AS fgm_pg,
  s.fga_pg             AS fga_pg,
  s.advanced_available AS advanced_available,
  s.updated_at_utc     AS updated_at_utc,
  s.silver_loaded_at   AS silver_loaded_at
FROM nba.silver.player_boxscores_staged s
CROSS JOIN nba.silver.publish_gate g;

-- win_stats (published)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.win_stats (
  season                   STRING,
  team_id                  STRING,
  scored_100_wins          INT,
  scored_100_losses        INT,
  opp_scored_100_wins      INT,
  opp_scored_100_losses    INT,
  margin_3_or_less_wins    INT,
  margin_3_or_less_losses  INT,
  margin_10_or_more_wins   INT,
  margin_10_or_more_losses INT,
  led_fg_pct_wins          INT,
  led_fg_pct_losses        INT,
  led_reb_wins             INT,
  led_reb_losses           INT,
  fewer_turnovers_wins     INT,
  fewer_turnovers_losses   INT,
  updated_at_utc           TIMESTAMP,
  silver_loaded_at         TIMESTAMP,
  CONSTRAINT pk_win_stats PRIMARY KEY (season, team_id),
  CONSTRAINT fk_win_stats_team FOREIGN KEY (season, team_id)
    REFERENCES nba.silver.team_descriptions (season, team_id)
)
COMMENT 'Team x season. Season-to-date W-L record within each situational split. 30 rows per season.'
AS
SELECT
  s.season                   AS season,
  s.team_id                  AS team_id,
  s.scored_100_wins          AS scored_100_wins,
  s.scored_100_losses        AS scored_100_losses,
  s.opp_scored_100_wins      AS opp_scored_100_wins,
  s.opp_scored_100_losses    AS opp_scored_100_losses,
  s.margin_3_or_less_wins    AS margin_3_or_less_wins,
  s.margin_3_or_less_losses  AS margin_3_or_less_losses,
  s.margin_10_or_more_wins   AS margin_10_or_more_wins,
  s.margin_10_or_more_losses AS margin_10_or_more_losses,
  s.led_fg_pct_wins          AS led_fg_pct_wins,
  s.led_fg_pct_losses        AS led_fg_pct_losses,
  s.led_reb_wins             AS led_reb_wins,
  s.led_reb_losses           AS led_reb_losses,
  s.fewer_turnovers_wins     AS fewer_turnovers_wins,
  s.fewer_turnovers_losses   AS fewer_turnovers_losses,
  s.updated_at_utc           AS updated_at_utc,
  s.silver_loaded_at         AS silver_loaded_at
FROM nba.silver.win_stats_staged s
CROSS JOIN nba.silver.publish_gate g;

-- team_season_stats (published)

CREATE OR REFRESH MATERIALIZED VIEW nba.silver.team_season_stats (
  season                   STRING,
  team_id                  STRING,
  restricted_area_fgm      INT,
  restricted_area_fga      INT,
  restricted_area_fg_pct   DOUBLE,
  paint_non_ra_fgm         INT,
  paint_non_ra_fga         INT,
  paint_non_ra_fg_pct      DOUBLE,
  mid_range_fgm            INT,
  mid_range_fga            INT,
  mid_range_fg_pct         DOUBLE,
  left_corner_3_fgm        INT,
  left_corner_3_fga        INT,
  left_corner_3_fg_pct     DOUBLE,
  right_corner_3_fgm       INT,
  right_corner_3_fga       INT,
  right_corner_3_fg_pct    DOUBLE,
  above_the_break_3_fgm    INT,
  above_the_break_3_fga    INT,
  above_the_break_3_fg_pct DOUBLE,
  corner_3_fgm             INT,
  corner_3_fga             INT,
  corner_3_fg_pct          DOUBLE,
  games_played             INT,
  d_fgm                    INT,
  d_fga                    INT,
  d_fg_pct                 DOUBLE,
  normal_fg_pct            DOUBLE,
  d_shooting_diff          DOUBLE,
  w_clutch                 INT,
  l_clutch                 INT,
  fgm_clutch               INT,
  fga_clutch               INT,
  fg_pct_clutch            DOUBLE,
  fg3m_clutch              INT,
  fg3a_clutch              INT,
  fg3_pct_clutch           DOUBLE,
  ftm_clutch               INT,
  fta_clutch               INT,
  ft_pct_clutch            DOUBLE,
  oreb_clutch              INT,
  dreb_clutch              INT,
  reb_clutch               INT,
  ast_clutch               INT,
  tov_clutch               INT,
  stl_clutch               INT,
  blk_clutch               INT,
  blka_clutch              INT,
  pf_clutch                INT,
  pfd_clutch               INT,
  pts_clutch               INT,
  plus_minus_clutch        INT,
  fga_frequency_opp        DOUBLE,
  fgm_opp                  INT,
  fga_opp                  INT,
  fg_pct_opp               DOUBLE,
  efg_pct_opp              DOUBLE,
  fg2a_frequency_opp       DOUBLE,
  fg2m_opp                 INT,
  fg2a_opp                 INT,
  fg2_pct_opp              DOUBLE,
  fg3a_frequency_opp       DOUBLE,
  fg3m_opp                 INT,
  fg3a_opp                 INT,
  fg3_pct_opp              DOUBLE,
  updated_at_utc           TIMESTAMP,
  silver_loaded_at         TIMESTAMP,
  CONSTRAINT pk_team_season_stats PRIMARY KEY (season, team_id),
  CONSTRAINT fk_team_season_stats_team FOREIGN KEY (season, team_id)
    REFERENCES nba.silver.team_descriptions (season, team_id)
)
COMMENT 'Team x season profile: shot locations, defended shooting, clutch, opponent shot mix. Season-to-date, 30 rows per season. Not game grain -- aggregate a game-grain fact to (season, team_id) before joining, or it fans out.'
AS
SELECT
  s.season                   AS season,
  s.team_id                  AS team_id,
  s.restricted_area_fgm      AS restricted_area_fgm,
  s.restricted_area_fga      AS restricted_area_fga,
  s.restricted_area_fg_pct   AS restricted_area_fg_pct,
  s.paint_non_ra_fgm         AS paint_non_ra_fgm,
  s.paint_non_ra_fga         AS paint_non_ra_fga,
  s.paint_non_ra_fg_pct      AS paint_non_ra_fg_pct,
  s.mid_range_fgm            AS mid_range_fgm,
  s.mid_range_fga            AS mid_range_fga,
  s.mid_range_fg_pct         AS mid_range_fg_pct,
  s.left_corner_3_fgm        AS left_corner_3_fgm,
  s.left_corner_3_fga        AS left_corner_3_fga,
  s.left_corner_3_fg_pct     AS left_corner_3_fg_pct,
  s.right_corner_3_fgm       AS right_corner_3_fgm,
  s.right_corner_3_fga       AS right_corner_3_fga,
  s.right_corner_3_fg_pct    AS right_corner_3_fg_pct,
  s.above_the_break_3_fgm    AS above_the_break_3_fgm,
  s.above_the_break_3_fga    AS above_the_break_3_fga,
  s.above_the_break_3_fg_pct AS above_the_break_3_fg_pct,
  s.corner_3_fgm             AS corner_3_fgm,
  s.corner_3_fga             AS corner_3_fga,
  s.corner_3_fg_pct          AS corner_3_fg_pct,
  s.games_played             AS games_played,
  s.d_fgm                    AS d_fgm,
  s.d_fga                    AS d_fga,
  s.d_fg_pct                 AS d_fg_pct,
  s.normal_fg_pct            AS normal_fg_pct,
  s.d_shooting_diff          AS d_shooting_diff,
  s.w_clutch                 AS w_clutch,
  s.l_clutch                 AS l_clutch,
  s.fgm_clutch               AS fgm_clutch,
  s.fga_clutch               AS fga_clutch,
  s.fg_pct_clutch            AS fg_pct_clutch,
  s.fg3m_clutch              AS fg3m_clutch,
  s.fg3a_clutch              AS fg3a_clutch,
  s.fg3_pct_clutch           AS fg3_pct_clutch,
  s.ftm_clutch               AS ftm_clutch,
  s.fta_clutch               AS fta_clutch,
  s.ft_pct_clutch            AS ft_pct_clutch,
  s.oreb_clutch              AS oreb_clutch,
  s.dreb_clutch              AS dreb_clutch,
  s.reb_clutch               AS reb_clutch,
  s.ast_clutch               AS ast_clutch,
  s.tov_clutch               AS tov_clutch,
  s.stl_clutch               AS stl_clutch,
  s.blk_clutch               AS blk_clutch,
  s.blka_clutch              AS blka_clutch,
  s.pf_clutch                AS pf_clutch,
  s.pfd_clutch               AS pfd_clutch,
  s.pts_clutch               AS pts_clutch,
  s.plus_minus_clutch        AS plus_minus_clutch,
  s.fga_frequency_opp        AS fga_frequency_opp,
  s.fgm_opp                  AS fgm_opp,
  s.fga_opp                  AS fga_opp,
  s.fg_pct_opp               AS fg_pct_opp,
  s.efg_pct_opp              AS efg_pct_opp,
  s.fg2a_frequency_opp       AS fg2a_frequency_opp,
  s.fg2m_opp                 AS fg2m_opp,
  s.fg2a_opp                 AS fg2a_opp,
  s.fg2_pct_opp              AS fg2_pct_opp,
  s.fg3a_frequency_opp       AS fg3a_frequency_opp,
  s.fg3m_opp                 AS fg3m_opp,
  s.fg3a_opp                 AS fg3a_opp,
  s.fg3_pct_opp              AS fg3_pct_opp,
  s.updated_at_utc           AS updated_at_utc,
  s.silver_loaded_at         AS silver_loaded_at
FROM nba.silver.team_season_stats_staged s
CROSS JOIN nba.silver.publish_gate g;