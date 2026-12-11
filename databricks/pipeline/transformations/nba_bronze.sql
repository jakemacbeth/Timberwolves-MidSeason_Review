--  BRONZE DDL
--  Source : /Volumes/nba/bronze/landing/<endpoint>/*.json
--  Rebuild: safe to re-run; reads every snapshot in the folder

USE CATALOG nba;
USE SCHEMA bronze;

-- game grain 

CREATE OR REFRESH STREAMING TABLE team_trad (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(GAME_ID RLIKE '^[0-9]{10}$'
      AND TEAM_ID RLIKE '^[0-9]+$'
      AND TRY_CAST(GAME_DATE AS DATE) IS NOT NULL, false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT valid_labels EXPECT (
      coalesce(WL IN ('W','L'), true)
      AND coalesce(MATCHUP RLIKE ' (vs\\.|@) ', true)
  ),
  CONSTRAINT team_minutes_plausible EXPECT (
      coalesce(TRY_CAST(MIN AS INT) BETWEEN 240 AND 400, true)
  ),
  CONSTRAINT counting_stats_plausible EXPECT (
      coalesce(TRY_CAST(PTS AS INT) BETWEEN 0 AND 200, true)
      AND coalesce(TRY_CAST(REB AS INT) BETWEEN 0 AND 120, true)
      AND coalesce(TRY_CAST(AST AS INT) BETWEEN 0 AND 60, true)
      AND coalesce(TRY_CAST(TOV AS INT) BETWEEN 0 AND 50, true)
      AND coalesce(TRY_CAST(PF AS INT) BETWEEN 0 AND 60, true)
      AND coalesce(TRY_CAST(STL AS INT) BETWEEN 0 AND 30, true)
      AND coalesce(TRY_CAST(BLK AS INT) BETWEEN 0 AND 30, true)
  ),
  CONSTRAINT makes_not_over_attempts EXPECT (
      coalesce(TRY_CAST(FGM AS INT) <= TRY_CAST(FGA AS INT), true)
      AND coalesce(TRY_CAST(FG3M AS INT) <= TRY_CAST(FG3A AS INT), true)
      AND coalesce(TRY_CAST(FTM AS INT) <= TRY_CAST(FTA AS INT), true)
      AND coalesce(TRY_CAST(FG3M AS INT) <= TRY_CAST(FGM AS INT), true)
  ),
  CONSTRAINT rebounds_sum_to_total EXPECT (
      coalesce(TRY_CAST(OREB AS INT) + TRY_CAST(DREB AS INT) = TRY_CAST(REB AS INT), true)
  ),
  CONSTRAINT points_match_shot_chart EXPECT (
      coalesce(TRY_CAST(PTS AS INT) = 2 * TRY_CAST(FGM AS INT) + TRY_CAST(FG3M AS INT) + TRY_CAST(FTM AS INT), true)
  ),
  CONSTRAINT percentages_in_range EXPECT (
      coalesce(TRY_CAST(FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(FG3_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(FT_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
  )
)
COMMENT 'LeagueGameLog — team traditional boxscore per game'
AS WITH team_trad_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/team_trad/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['SEASON_ID'] AS SEASON_ID,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_ABBREVIATION'] AS TEAM_ABBREVIATION,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['GAME_ID'] AS GAME_ID,
       cols['GAME_DATE'] AS GAME_DATE,
       cols['MATCHUP'] AS MATCHUP,
       cols['WL'] AS WL,
       cols['MIN'] AS MIN,
       cols['FGM'] AS FGM,
       cols['FGA'] AS FGA,
       cols['FG_PCT'] AS FG_PCT,
       cols['FG3M'] AS FG3M,
       cols['FG3A'] AS FG3A,
       cols['FG3_PCT'] AS FG3_PCT,
       cols['FTM'] AS FTM,
       cols['FTA'] AS FTA,
       cols['FT_PCT'] AS FT_PCT,
       cols['OREB'] AS OREB,
       cols['DREB'] AS DREB,
       cols['REB'] AS REB,
       cols['AST'] AS AST,
       cols['STL'] AS STL,
       cols['BLK'] AS BLK,
       cols['TOV'] AS TOV,
       cols['PF'] AS PF,
       cols['PTS'] AS PTS,
       cols['PLUS_MINUS'] AS PLUS_MINUS,
       cols['VIDEO_AVAILABLE'] AS VIDEO_AVAILABLE,
       current_timestamp() AS bronze_loaded_at
FROM STREAM team_trad_exploded;

CREATE OR REFRESH STREAMING TABLE team_adv (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(GAME_ID RLIKE '^[0-9]{10}$'
      AND TEAM_ID RLIKE '^[0-9]+$'
      AND TRY_CAST(GAME_DATE AS DATE) IS NOT NULL, false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT ratings_plausible EXPECT (
      coalesce(TRY_CAST(OFF_RATING AS DOUBLE) BETWEEN 50 AND 200, true)
      AND coalesce(TRY_CAST(DEF_RATING AS DOUBLE) BETWEEN 50 AND 200, true)
      AND coalesce(TRY_CAST(NET_RATING AS DOUBLE) BETWEEN -100 AND 100, true)
  ),
  CONSTRAINT net_rating_is_off_minus_def EXPECT (
      coalesce(abs(TRY_CAST(NET_RATING AS DOUBLE) - (TRY_CAST(OFF_RATING AS DOUBLE) - TRY_CAST(DEF_RATING AS DOUBLE))) <= 0.2, true)
  ),
  CONSTRAINT pace_and_possessions_plausible EXPECT (
      coalesce(TRY_CAST(PACE AS DOUBLE) BETWEEN 50 AND 150, true)
      AND coalesce(TRY_CAST(POSS AS INT) BETWEEN 50 AND 150, true)
  ),
  CONSTRAINT shares_in_range EXPECT (
      coalesce(TRY_CAST(AST_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(OREB_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(DREB_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(REB_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(TM_TOV_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
  ),
  CONSTRAINT shooting_efficiency_in_range EXPECT (
      coalesce(TRY_CAST(EFG_PCT AS DOUBLE) BETWEEN 0 AND 2, true)
      AND coalesce(TRY_CAST(TS_PCT AS DOUBLE) BETWEEN 0 AND 2, true)
  ),
  CONSTRAINT team_pie_in_range EXPECT (
      coalesce(TRY_CAST(PIE AS DOUBLE) BETWEEN 0 AND 1, true)
  )
)
COMMENT 'TeamGameLogs — team advanced boxscore per game'
AS WITH team_adv_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/team_adv/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['SEASON_YEAR'] AS SEASON_YEAR,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_ABBREVIATION'] AS TEAM_ABBREVIATION,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['GAME_ID'] AS GAME_ID,
       cols['GAME_DATE'] AS GAME_DATE,
       cols['MATCHUP'] AS MATCHUP,
       cols['WL'] AS WL,
       cols['MIN'] AS MIN,
       cols['E_OFF_RATING'] AS E_OFF_RATING,
       cols['OFF_RATING'] AS OFF_RATING,
       cols['E_DEF_RATING'] AS E_DEF_RATING,
       cols['DEF_RATING'] AS DEF_RATING,
       cols['E_NET_RATING'] AS E_NET_RATING,
       cols['NET_RATING'] AS NET_RATING,
       cols['AST_PCT'] AS AST_PCT,
       cols['AST_TO'] AS AST_TO,
       cols['AST_RATIO'] AS AST_RATIO,
       cols['OREB_PCT'] AS OREB_PCT,
       cols['DREB_PCT'] AS DREB_PCT,
       cols['REB_PCT'] AS REB_PCT,
       cols['TM_TOV_PCT'] AS TM_TOV_PCT,
       cols['EFG_PCT'] AS EFG_PCT,
       cols['TS_PCT'] AS TS_PCT,
       cols['E_PACE'] AS E_PACE,
       cols['PACE'] AS PACE,
       cols['PACE_PER40'] AS PACE_PER40,
       cols['POSS'] AS POSS,
       cols['PIE'] AS PIE,
       cols['GP_RANK'] AS GP_RANK,
       cols['W_RANK'] AS W_RANK,
       cols['L_RANK'] AS L_RANK,
       cols['W_PCT_RANK'] AS W_PCT_RANK,
       cols['MIN_RANK'] AS MIN_RANK,
       cols['OFF_RATING_RANK'] AS OFF_RATING_RANK,
       cols['DEF_RATING_RANK'] AS DEF_RATING_RANK,
       cols['NET_RATING_RANK'] AS NET_RATING_RANK,
       cols['AST_PCT_RANK'] AS AST_PCT_RANK,
       cols['AST_TO_RANK'] AS AST_TO_RANK,
       cols['AST_RATIO_RANK'] AS AST_RATIO_RANK,
       cols['OREB_PCT_RANK'] AS OREB_PCT_RANK,
       cols['DREB_PCT_RANK'] AS DREB_PCT_RANK,
       cols['REB_PCT_RANK'] AS REB_PCT_RANK,
       cols['TM_TOV_PCT_RANK'] AS TM_TOV_PCT_RANK,
       cols['EFG_PCT_RANK'] AS EFG_PCT_RANK,
       cols['TS_PCT_RANK'] AS TS_PCT_RANK,
       cols['PACE_RANK'] AS PACE_RANK,
       cols['PIE_RANK'] AS PIE_RANK,
       cols['AVAILABLE_FLAG'] AS AVAILABLE_FLAG,
       current_timestamp() AS bronze_loaded_at
FROM STREAM team_adv_exploded;

CREATE OR REFRESH STREAMING TABLE player_trad (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(GAME_ID RLIKE '^[0-9]{10}$'
      AND PLAYER_ID RLIKE '^[0-9]+$'
      AND TRY_CAST(GAME_DATE AS DATE) IS NOT NULL, false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT valid_labels EXPECT (
      coalesce(WL IN ('W','L'), true)
      AND coalesce(MATCHUP RLIKE ' (vs\\.|@) ', true)
  ),
  CONSTRAINT player_minutes_plausible EXPECT (
      coalesce(TRY_CAST(MIN AS INT) BETWEEN 0 AND 70, true)
  ),
  CONSTRAINT counting_stats_plausible EXPECT (
      coalesce(TRY_CAST(PTS AS INT) BETWEEN 0 AND 105, true)
      AND coalesce(TRY_CAST(REB AS INT) BETWEEN 0 AND 60, true)
      AND coalesce(TRY_CAST(AST AS INT) BETWEEN 0 AND 35, true)
      AND coalesce(TRY_CAST(TOV AS INT) BETWEEN 0 AND 20, true)
      AND coalesce(TRY_CAST(PF AS INT) BETWEEN 0 AND 6, true)
      AND coalesce(TRY_CAST(STL AS INT) BETWEEN 0 AND 15, true)
      AND coalesce(TRY_CAST(BLK AS INT) BETWEEN 0 AND 20, true)
  ),
  CONSTRAINT makes_not_over_attempts EXPECT (
      coalesce(TRY_CAST(FGM AS INT) <= TRY_CAST(FGA AS INT), true)
      AND coalesce(TRY_CAST(FG3M AS INT) <= TRY_CAST(FG3A AS INT), true)
      AND coalesce(TRY_CAST(FTM AS INT) <= TRY_CAST(FTA AS INT), true)
      AND coalesce(TRY_CAST(FG3M AS INT) <= TRY_CAST(FGM AS INT), true)
  ),
  CONSTRAINT rebounds_sum_to_total EXPECT (
      coalesce(TRY_CAST(OREB AS INT) + TRY_CAST(DREB AS INT) = TRY_CAST(REB AS INT), true)
  ),
  CONSTRAINT points_match_shot_chart EXPECT (
      coalesce(TRY_CAST(PTS AS INT) = 2 * TRY_CAST(FGM AS INT) + TRY_CAST(FG3M AS INT) + TRY_CAST(FTM AS INT), true)
  ),
  CONSTRAINT percentages_in_range EXPECT (
      coalesce(TRY_CAST(FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(FG3_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(FT_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
  )
)
COMMENT 'LeagueGameLog — player traditional boxscore per game'
AS WITH player_trad_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/player_trad/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['SEASON_ID'] AS SEASON_ID,
       cols['PLAYER_ID'] AS PLAYER_ID,
       cols['PLAYER_NAME'] AS PLAYER_NAME,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_ABBREVIATION'] AS TEAM_ABBREVIATION,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['GAME_ID'] AS GAME_ID,
       cols['GAME_DATE'] AS GAME_DATE,
       cols['MATCHUP'] AS MATCHUP,
       cols['WL'] AS WL,
       cols['MIN'] AS MIN,
       cols['FGM'] AS FGM,
       cols['FGA'] AS FGA,
       cols['FG_PCT'] AS FG_PCT,
       cols['FG3M'] AS FG3M,
       cols['FG3A'] AS FG3A,
       cols['FG3_PCT'] AS FG3_PCT,
       cols['FTM'] AS FTM,
       cols['FTA'] AS FTA,
       cols['FT_PCT'] AS FT_PCT,
       cols['OREB'] AS OREB,
       cols['DREB'] AS DREB,
       cols['REB'] AS REB,
       cols['AST'] AS AST,
       cols['STL'] AS STL,
       cols['BLK'] AS BLK,
       cols['TOV'] AS TOV,
       cols['PF'] AS PF,
       cols['PTS'] AS PTS,
       cols['PLUS_MINUS'] AS PLUS_MINUS,
       cols['FANTASY_PTS'] AS FANTASY_PTS,
       cols['VIDEO_AVAILABLE'] AS VIDEO_AVAILABLE,
       current_timestamp() AS bronze_loaded_at
FROM STREAM player_trad_exploded;

CREATE OR REFRESH STREAMING TABLE player_adv (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(GAME_ID RLIKE '^[0-9]{10}$'
      AND PLAYER_ID RLIKE '^[0-9]+$'
      AND TRY_CAST(GAME_DATE AS DATE) IS NOT NULL, false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT shares_in_range EXPECT (
      coalesce(TRY_CAST(AST_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(OREB_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(DREB_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(REB_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(TM_TOV_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(USG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
  ),
  CONSTRAINT shooting_efficiency_in_range EXPECT (
      coalesce(TRY_CAST(EFG_PCT AS DOUBLE) BETWEEN 0 AND 2, true)
      AND coalesce(TRY_CAST(TS_PCT AS DOUBLE) BETWEEN 0 AND 2, true)
  ),
  CONSTRAINT single_game_rates_not_absurd EXPECT (
      coalesce(TRY_CAST(OFF_RATING AS DOUBLE) BETWEEN 0 AND 400, true)
      AND coalesce(TRY_CAST(DEF_RATING AS DOUBLE) BETWEEN 0 AND 400, true)
      AND coalesce(TRY_CAST(PACE AS DOUBLE) BETWEEN 0 AND 2000, true)
      AND coalesce(TRY_CAST(PIE AS DOUBLE) BETWEEN -5 AND 5, true)
      AND coalesce(TRY_CAST(POSS AS INT) BETWEEN 0 AND 150, true)
  ),
  CONSTRAINT makes_not_over_attempts EXPECT (
      coalesce(TRY_CAST(FGM AS INT) <= TRY_CAST(FGA AS INT), true)
  )
)
COMMENT 'playergamelogs — player advanced boxscore per game'
AS WITH player_adv_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/player_adv/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['SEASON_YEAR'] AS SEASON_YEAR,
       cols['PLAYER_ID'] AS PLAYER_ID,
       cols['PLAYER_NAME'] AS PLAYER_NAME,
       cols['NICKNAME'] AS NICKNAME,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_ABBREVIATION'] AS TEAM_ABBREVIATION,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['GAME_ID'] AS GAME_ID,
       cols['GAME_DATE'] AS GAME_DATE,
       cols['MATCHUP'] AS MATCHUP,
       cols['WL'] AS WL,
       cols['MIN'] AS MIN,
       cols['E_OFF_RATING'] AS E_OFF_RATING,
       cols['OFF_RATING'] AS OFF_RATING,
       cols['sp_work_OFF_RATING'] AS sp_work_OFF_RATING,
       cols['E_DEF_RATING'] AS E_DEF_RATING,
       cols['DEF_RATING'] AS DEF_RATING,
       cols['sp_work_DEF_RATING'] AS sp_work_DEF_RATING,
       cols['E_NET_RATING'] AS E_NET_RATING,
       cols['NET_RATING'] AS NET_RATING,
       cols['sp_work_NET_RATING'] AS sp_work_NET_RATING,
       cols['AST_PCT'] AS AST_PCT,
       cols['AST_TO'] AS AST_TO,
       cols['AST_RATIO'] AS AST_RATIO,
       cols['OREB_PCT'] AS OREB_PCT,
       cols['DREB_PCT'] AS DREB_PCT,
       cols['REB_PCT'] AS REB_PCT,
       cols['TM_TOV_PCT'] AS TM_TOV_PCT,
       cols['E_TOV_PCT'] AS E_TOV_PCT,
       cols['EFG_PCT'] AS EFG_PCT,
       cols['TS_PCT'] AS TS_PCT,
       cols['USG_PCT'] AS USG_PCT,
       cols['E_USG_PCT'] AS E_USG_PCT,
       cols['E_PACE'] AS E_PACE,
       cols['PACE'] AS PACE,
       cols['PACE_PER40'] AS PACE_PER40,
       cols['sp_work_PACE'] AS sp_work_PACE,
       cols['PIE'] AS PIE,
       cols['POSS'] AS POSS,
       cols['FGM'] AS FGM,
       cols['FGA'] AS FGA,
       cols['FGM_PG'] AS FGM_PG,
       cols['FGA_PG'] AS FGA_PG,
       cols['FG_PCT'] AS FG_PCT,
       cols['GP_RANK'] AS GP_RANK,
       cols['W_RANK'] AS W_RANK,
       cols['L_RANK'] AS L_RANK,
       cols['W_PCT_RANK'] AS W_PCT_RANK,
       cols['MIN_RANK'] AS MIN_RANK,
       cols['E_OFF_RATING_RANK'] AS E_OFF_RATING_RANK,
       cols['OFF_RATING_RANK'] AS OFF_RATING_RANK,
       cols['sp_work_OFF_RATING_RANK'] AS sp_work_OFF_RATING_RANK,
       cols['E_DEF_RATING_RANK'] AS E_DEF_RATING_RANK,
       cols['DEF_RATING_RANK'] AS DEF_RATING_RANK,
       cols['sp_work_DEF_RATING_RANK'] AS sp_work_DEF_RATING_RANK,
       cols['E_NET_RATING_RANK'] AS E_NET_RATING_RANK,
       cols['NET_RATING_RANK'] AS NET_RATING_RANK,
       cols['sp_work_NET_RATING_RANK'] AS sp_work_NET_RATING_RANK,
       cols['AST_PCT_RANK'] AS AST_PCT_RANK,
       cols['AST_TO_RANK'] AS AST_TO_RANK,
       cols['AST_RATIO_RANK'] AS AST_RATIO_RANK,
       cols['OREB_PCT_RANK'] AS OREB_PCT_RANK,
       cols['DREB_PCT_RANK'] AS DREB_PCT_RANK,
       cols['REB_PCT_RANK'] AS REB_PCT_RANK,
       cols['TM_TOV_PCT_RANK'] AS TM_TOV_PCT_RANK,
       cols['E_TOV_PCT_RANK'] AS E_TOV_PCT_RANK,
       cols['EFG_PCT_RANK'] AS EFG_PCT_RANK,
       cols['TS_PCT_RANK'] AS TS_PCT_RANK,
       cols['USG_PCT_RANK'] AS USG_PCT_RANK,
       cols['E_USG_PCT_RANK'] AS E_USG_PCT_RANK,
       cols['E_PACE_RANK'] AS E_PACE_RANK,
       cols['PACE_RANK'] AS PACE_RANK,
       cols['sp_work_PACE_RANK'] AS sp_work_PACE_RANK,
       cols['PIE_RANK'] AS PIE_RANK,
       cols['FGM_RANK'] AS FGM_RANK,
       cols['FGA_RANK'] AS FGA_RANK,
       cols['FGM_PG_RANK'] AS FGM_PG_RANK,
       cols['FGA_PG_RANK'] AS FGA_PG_RANK,
       cols['FG_PCT_RANK'] AS FG_PCT_RANK,
       cols['AVAILABLE_FLAG'] AS AVAILABLE_FLAG,
       cols['MIN_SEC'] AS MIN_SEC,
       cols['TEAM_COUNT'] AS TEAM_COUNT,
       current_timestamp() AS bronze_loaded_at
FROM STREAM player_adv_exploded;

-- season to date grain
CREATE OR REFRESH STREAMING TABLE standings (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(SeasonID RLIKE '^[0-9]{5}$'
      AND TeamID RLIKE '^[0-9]+$', false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TeamID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT valid_conference_and_division EXPECT (
      coalesce(Conference IN ('East','West'), true)
      AND coalesce(Division IN ('Atlantic','Central','Southeast','Northwest','Pacific','Southwest'), true)
  ),
  CONSTRAINT record_strings_well_formed EXPECT (
      coalesce(Record RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(HOME RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(ROAD RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(ConferenceRecord RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(DivisionRecord RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(L10 RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(Score100PTS RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(OppScore100PTS RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(ThreePTSOrLess RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(TenPTSOrMore RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(LeadInFGPCT RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(LeadInReb RLIKE '^[0-9]+-[0-9]+$', true)
      AND coalesce(FewerTurnovers RLIKE '^[0-9]+-[0-9]+$', true)
  ),
  CONSTRAINT games_played_within_season EXPECT (
      coalesce(TRY_CAST(WINS AS INT) + TRY_CAST(LOSSES AS INT) BETWEEN 0 AND 82, true)
  ),
  CONSTRAINT win_pct_matches_record EXPECT (
      coalesce(TRY_CAST(WINS AS INT) + TRY_CAST(LOSSES AS INT) = 0 OR abs(TRY_CAST(WinPCT AS DOUBLE) - TRY_CAST(WINS AS INT) / CAST(TRY_CAST(WINS AS INT) + TRY_CAST(LOSSES AS INT) AS DOUBLE)) <= 0.001, true)
  ),
  CONSTRAINT home_plus_road_equals_overall EXPECT (
      coalesce(TRY_CAST(split_part(HOME, '-', 1) AS INT) + TRY_CAST(split_part(ROAD, '-', 1) AS INT)
          = TRY_CAST(split_part(Record, '-', 1) AS INT), true)
      AND coalesce(TRY_CAST(split_part(HOME, '-', 2) AS INT) + TRY_CAST(split_part(ROAD, '-', 2) AS INT)
          = TRY_CAST(split_part(Record, '-', 2) AS INT), true)
  ),
  CONSTRAINT ranks_in_range EXPECT (
      coalesce(TRY_CAST(PlayoffRank AS INT) BETWEEN 1 AND 15, true)
      AND coalesce(TRY_CAST(DivisionRank AS INT) BETWEEN 1 AND 5, true)
  )
)
COMMENT 'LeagueStandingsV3 — conference, division, records season to date'
AS WITH standings_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/standings/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['LeagueID'] AS LeagueID,
       cols['SeasonID'] AS SeasonID,
       cols['TeamID'] AS TeamID,
       cols['TeamCity'] AS TeamCity,
       cols['TeamName'] AS TeamName,
       cols['TeamSlug'] AS TeamSlug,
       cols['Conference'] AS Conference,
       cols['ConferenceRecord'] AS ConferenceRecord,
       cols['PlayoffRank'] AS PlayoffRank,
       cols['ClinchIndicator'] AS ClinchIndicator,
       cols['Division'] AS Division,
       cols['DivisionRecord'] AS DivisionRecord,
       cols['DivisionRank'] AS DivisionRank,
       cols['WINS'] AS WINS,
       cols['LOSSES'] AS LOSSES,
       cols['WinPCT'] AS WinPCT,
       cols['LeagueRank'] AS LeagueRank,
       cols['Record'] AS Record,
       cols['HOME'] AS HOME,
       cols['ROAD'] AS ROAD,
       cols['L10'] AS L10,
       cols['Last10Home'] AS Last10Home,
       cols['Last10Road'] AS Last10Road,
       cols['OT'] AS OT,
       cols['ThreePTSOrLess'] AS ThreePTSOrLess,
       cols['TenPTSOrMore'] AS TenPTSOrMore,
       cols['LongHomeStreak'] AS LongHomeStreak,
       cols['strLongHomeStreak'] AS strLongHomeStreak,
       cols['LongRoadStreak'] AS LongRoadStreak,
       cols['strLongRoadStreak'] AS strLongRoadStreak,
       cols['LongWinStreak'] AS LongWinStreak,
       cols['LongLossStreak'] AS LongLossStreak,
       cols['CurrentHomeStreak'] AS CurrentHomeStreak,
       cols['strCurrentHomeStreak'] AS strCurrentHomeStreak,
       cols['CurrentRoadStreak'] AS CurrentRoadStreak,
       cols['strCurrentRoadStreak'] AS strCurrentRoadStreak,
       cols['CurrentStreak'] AS CurrentStreak,
       cols['strCurrentStreak'] AS strCurrentStreak,
       cols['ConferenceGamesBack'] AS ConferenceGamesBack,
       cols['DivisionGamesBack'] AS DivisionGamesBack,
       cols['ClinchedConferenceTitle'] AS ClinchedConferenceTitle,
       cols['ClinchedDivisionTitle'] AS ClinchedDivisionTitle,
       cols['ClinchedPlayoffBirth'] AS ClinchedPlayoffBirth,
       cols['ClinchedPlayIn'] AS ClinchedPlayIn,
       cols['EliminatedConference'] AS EliminatedConference,
       cols['EliminatedDivision'] AS EliminatedDivision,
       cols['AheadAtHalf'] AS AheadAtHalf,
       cols['BehindAtHalf'] AS BehindAtHalf,
       cols['TiedAtHalf'] AS TiedAtHalf,
       cols['AheadAtThird'] AS AheadAtThird,
       cols['BehindAtThird'] AS BehindAtThird,
       cols['TiedAtThird'] AS TiedAtThird,
       cols['Score100PTS'] AS Score100PTS,
       cols['OppScore100PTS'] AS OppScore100PTS,
       cols['OppOver500'] AS OppOver500,
       cols['LeadInFGPCT'] AS LeadInFGPCT,
       cols['LeadInReb'] AS LeadInReb,
       cols['FewerTurnovers'] AS FewerTurnovers,
       cols['PointsPG'] AS PointsPG,
       cols['OppPointsPG'] AS OppPointsPG,
       cols['DiffPointsPG'] AS DiffPointsPG,
       cols['vsEast'] AS vsEast,
       cols['vsAtlantic'] AS vsAtlantic,
       cols['vsCentral'] AS vsCentral,
       cols['vsSoutheast'] AS vsSoutheast,
       cols['vsWest'] AS vsWest,
       cols['vsNorthwest'] AS vsNorthwest,
       cols['vsPacific'] AS vsPacific,
       cols['vsSouthwest'] AS vsSouthwest,
       cols['Jan'] AS Jan,
       cols['Feb'] AS Feb,
       cols['Mar'] AS Mar,
       cols['Apr'] AS Apr,
       cols['May'] AS May,
       cols['Jun'] AS Jun,
       cols['Jul'] AS Jul,
       cols['Aug'] AS Aug,
       cols['Sep'] AS Sep,
       cols['Oct'] AS Oct,
       cols['Nov'] AS Nov,
       cols['Dec'] AS Dec,
       cols['Score_80_Plus'] AS Score_80_Plus,
       cols['Opp_Score_80_Plus'] AS Opp_Score_80_Plus,
       cols['Score_Below_80'] AS Score_Below_80,
       cols['Opp_Score_Below_80'] AS Opp_Score_Below_80,
       cols['TotalPoints'] AS TotalPoints,
       cols['OppTotalPoints'] AS OppTotalPoints,
       cols['DiffTotalPoints'] AS DiffTotalPoints,
       cols['LeagueGamesBack'] AS LeagueGamesBack,
       cols['PlayoffSeeding'] AS PlayoffSeeding,
       cols['ClinchedPostSeason'] AS ClinchedPostSeason,
       cols['NEUTRAL'] AS NEUTRAL,
       current_timestamp() AS bronze_loaded_at
FROM STREAM standings_exploded;

CREATE OR REFRESH STREAMING TABLE player_index (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(PERSON_ID RLIKE '^[0-9]+$', false)
  ),
  CONSTRAINT known_or_unsigned_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) = 0 OR TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT height_and_weight_plausible EXPECT (
      coalesce(HEIGHT RLIKE '^[0-9]-[0-9]{1,2}$', true)
      AND coalesce(TRY_CAST(WEIGHT AS INT) BETWEEN 120 AND 400, true)
  ),
  CONSTRAINT draft_values_plausible EXPECT (
      coalesce(TRY_CAST(DRAFT_ROUND AS INT) BETWEEN 1 AND 2, true)
      AND coalesce(TRY_CAST(DRAFT_NUMBER AS INT) BETWEEN 1 AND 75, true)
      AND coalesce(TRY_CAST(DRAFT_YEAR AS INT) BETWEEN 1947 AND 2100, true)
  ),
  CONSTRAINT career_years_ordered EXPECT (
      coalesce(TRY_CAST(FROM_YEAR AS INT) BETWEEN 1946 AND 2100, true)
      AND coalesce(TRY_CAST(TO_YEAR AS INT) BETWEEN 1946 AND 2100, true)
      AND coalesce(TRY_CAST(FROM_YEAR AS INT) <= TRY_CAST(TO_YEAR AS INT), true)
  ),
  CONSTRAINT roster_status_is_flag EXPECT (
      coalesce(TRY_CAST(TRY_CAST(ROSTER_STATUS AS DOUBLE) AS INT) IN (0, 1), true)
  )
)
COMMENT 'PlayerIndex — player biographical attributes'
AS WITH player_index_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/player_index/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['PERSON_ID'] AS PERSON_ID,
       cols['PLAYER_LAST_NAME'] AS PLAYER_LAST_NAME,
       cols['PLAYER_FIRST_NAME'] AS PLAYER_FIRST_NAME,
       cols['PLAYER_SLUG'] AS PLAYER_SLUG,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_SLUG'] AS TEAM_SLUG,
       cols['IS_DEFUNCT'] AS IS_DEFUNCT,
       cols['TEAM_CITY'] AS TEAM_CITY,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['TEAM_ABBREVIATION'] AS TEAM_ABBREVIATION,
       cols['JERSEY_NUMBER'] AS JERSEY_NUMBER,
       cols['POSITION'] AS POSITION,
       cols['HEIGHT'] AS HEIGHT,
       cols['WEIGHT'] AS WEIGHT,
       cols['COLLEGE'] AS COLLEGE,
       cols['COUNTRY'] AS COUNTRY,
       cols['DRAFT_YEAR'] AS DRAFT_YEAR,
       cols['DRAFT_ROUND'] AS DRAFT_ROUND,
       cols['DRAFT_NUMBER'] AS DRAFT_NUMBER,
       cols['ROSTER_STATUS'] AS ROSTER_STATUS,
       cols['FROM_YEAR'] AS FROM_YEAR,
       cols['TO_YEAR'] AS TO_YEAR,
       cols['PTS'] AS PTS,
       cols['REB'] AS REB,
       cols['AST'] AS AST,
       cols['STATS_TIMEFRAME'] AS STATS_TIMEFRAME,
       cols['SUPPLEMENTAL_STATUS'] AS SUPPLEMENTAL_STATUS,
       current_timestamp() AS bronze_loaded_at
FROM STREAM player_index_exploded;

CREATE OR REFRESH STREAMING TABLE team_shot_loc (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(TEAM_ID RLIKE '^[0-9]+$', false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT zone_makes_not_over_attempts EXPECT (
      coalesce(TRY_CAST(Restricted_Area_FGM AS INT) <= TRY_CAST(Restricted_Area_FGA AS INT), true)
      AND coalesce(TRY_CAST(In_The_Paint_Non_RA_FGM AS INT) <= TRY_CAST(In_The_Paint_Non_RA_FGA AS INT), true)
      AND coalesce(TRY_CAST(Mid_Range_FGM AS INT) <= TRY_CAST(Mid_Range_FGA AS INT), true)
      AND coalesce(TRY_CAST(Left_Corner_3_FGM AS INT) <= TRY_CAST(Left_Corner_3_FGA AS INT), true)
      AND coalesce(TRY_CAST(Right_Corner_3_FGM AS INT) <= TRY_CAST(Right_Corner_3_FGA AS INT), true)
      AND coalesce(TRY_CAST(Above_the_Break_3_FGM AS INT) <= TRY_CAST(Above_the_Break_3_FGA AS INT), true)
      AND coalesce(TRY_CAST(Backcourt_FGM AS INT) <= TRY_CAST(Backcourt_FGA AS INT), true)
      AND coalesce(TRY_CAST(Corner_3_FGM AS INT) <= TRY_CAST(Corner_3_FGA AS INT), true)
  ),
  CONSTRAINT zone_percentages_in_range EXPECT (
      coalesce(TRY_CAST(Restricted_Area_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(In_The_Paint_Non_RA_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(Mid_Range_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(Left_Corner_3_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(Right_Corner_3_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(Above_the_Break_3_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(Backcourt_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(Corner_3_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
  ),
  CONSTRAINT corner_threes_sum_to_total EXPECT (
      coalesce(TRY_CAST(Left_Corner_3_FGM AS INT) + TRY_CAST(Right_Corner_3_FGM AS INT) = TRY_CAST(Corner_3_FGM AS INT), true)
      AND coalesce(TRY_CAST(Left_Corner_3_FGA AS INT) + TRY_CAST(Right_Corner_3_FGA AS INT) = TRY_CAST(Corner_3_FGA AS INT), true)
  )
)
COMMENT 'LeagueDashTeamShotLocations — shooting by court zone season to date'
AS WITH team_shot_loc_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/team_shot_loc/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['Restricted_Area_FGM'] AS Restricted_Area_FGM,
       cols['Restricted_Area_FGA'] AS Restricted_Area_FGA,
       cols['Restricted_Area_FG_PCT'] AS Restricted_Area_FG_PCT,
       cols['In_The_Paint_(Non_RA)_FGM'] AS In_The_Paint_Non_RA_FGM,
       cols['In_The_Paint_(Non_RA)_FGA'] AS In_The_Paint_Non_RA_FGA,
       cols['In_The_Paint_(Non_RA)_FG_PCT'] AS In_The_Paint_Non_RA_FG_PCT,
       cols['Mid_Range_FGM'] AS Mid_Range_FGM,
       cols['Mid_Range_FGA'] AS Mid_Range_FGA,
       cols['Mid_Range_FG_PCT'] AS Mid_Range_FG_PCT,
       cols['Left_Corner_3_FGM'] AS Left_Corner_3_FGM,
       cols['Left_Corner_3_FGA'] AS Left_Corner_3_FGA,
       cols['Left_Corner_3_FG_PCT'] AS Left_Corner_3_FG_PCT,
       cols['Right_Corner_3_FGM'] AS Right_Corner_3_FGM,
       cols['Right_Corner_3_FGA'] AS Right_Corner_3_FGA,
       cols['Right_Corner_3_FG_PCT'] AS Right_Corner_3_FG_PCT,
       cols['Above_the_Break_3_FGM'] AS Above_the_Break_3_FGM,
       cols['Above_the_Break_3_FGA'] AS Above_the_Break_3_FGA,
       cols['Above_the_Break_3_FG_PCT'] AS Above_the_Break_3_FG_PCT,
       cols['Backcourt_FGM'] AS Backcourt_FGM,
       cols['Backcourt_FGA'] AS Backcourt_FGA,
       cols['Backcourt_FG_PCT'] AS Backcourt_FG_PCT,
       cols['Corner_3_FGM'] AS Corner_3_FGM,
       cols['Corner_3_FGA'] AS Corner_3_FGA,
       cols['Corner_3_FG_PCT'] AS Corner_3_FG_PCT,
       current_timestamp() AS bronze_loaded_at
FROM STREAM team_shot_loc_exploded;

CREATE OR REFRESH STREAMING TABLE opp_pt_shot (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(TEAM_ID RLIKE '^[0-9]+$', false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT makes_not_over_attempts EXPECT (
      coalesce(TRY_CAST(FGM AS INT) <= TRY_CAST(FGA AS INT), true)
      AND coalesce(TRY_CAST(FG2M AS INT) <= TRY_CAST(FG2A AS INT), true)
      AND coalesce(TRY_CAST(FG3M AS INT) <= TRY_CAST(FG3A AS INT), true)
  ),
  CONSTRAINT twos_plus_threes_equal_total EXPECT (
      coalesce(TRY_CAST(FG2M AS INT) + TRY_CAST(FG3M AS INT) = TRY_CAST(FGM AS INT), true)
      AND coalesce(TRY_CAST(FG2A AS INT) + TRY_CAST(FG3A AS INT) = TRY_CAST(FGA AS INT), true)
  ),
  CONSTRAINT shot_frequencies_sum_to_one EXPECT (
      coalesce(abs(TRY_CAST(FG2A_FREQUENCY AS DOUBLE) + TRY_CAST(FG3A_FREQUENCY AS DOUBLE) - 1.0) <= 0.01, true)
  ),
  CONSTRAINT percentages_in_range EXPECT (
      coalesce(TRY_CAST(FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(FG2_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(FG3_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(EFG_PCT AS DOUBLE) BETWEEN 0 AND 2, true)
  )
)
COMMENT 'LeagueDashOppPtShot — opponent shooting allowed season to date'
AS WITH opp_pt_shot_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/opp_pt_shot/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['TEAM_ABBREVIATION'] AS TEAM_ABBREVIATION,
       cols['GP'] AS GP,
       cols['G'] AS G,
       cols['FGA_FREQUENCY'] AS FGA_FREQUENCY,
       cols['FGM'] AS FGM,
       cols['FGA'] AS FGA,
       cols['FG_PCT'] AS FG_PCT,
       cols['EFG_PCT'] AS EFG_PCT,
       cols['FG2A_FREQUENCY'] AS FG2A_FREQUENCY,
       cols['FG2M'] AS FG2M,
       cols['FG2A'] AS FG2A,
       cols['FG2_PCT'] AS FG2_PCT,
       cols['FG3A_FREQUENCY'] AS FG3A_FREQUENCY,
       cols['FG3M'] AS FG3M,
       cols['FG3A'] AS FG3A,
       cols['FG3_PCT'] AS FG3_PCT,
       current_timestamp() AS bronze_loaded_at
FROM STREAM opp_pt_shot_exploded;

CREATE OR REFRESH STREAMING TABLE team_pt_defend (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(TEAM_ID RLIKE '^[0-9]+$', false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT makes_not_over_attempts EXPECT (
      coalesce(TRY_CAST(D_FGM AS INT) <= TRY_CAST(D_FGA AS INT), true)
  ),
  CONSTRAINT percentages_in_range EXPECT (
      coalesce(TRY_CAST(D_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(NORMAL_FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
  ),
  CONSTRAINT diff_is_defended_minus_normal EXPECT (
      coalesce(abs(TRY_CAST(PCT_PLUSMINUS AS DOUBLE) - (TRY_CAST(D_FG_PCT AS DOUBLE) - TRY_CAST(NORMAL_FG_PCT AS DOUBLE))) <= 0.002, true)
  )
)
COMMENT 'LeagueDashPtTeamDefend — opponent shooting allowed compared to their baseline season to date'
AS WITH team_pt_defend_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/team_pt_defend/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['TEAM_ABBREVIATION'] AS TEAM_ABBREVIATION,
       cols['GP'] AS GP,
       cols['G'] AS G,
       cols['FREQ'] AS FREQ,
       cols['D_FGM'] AS D_FGM,
       cols['D_FGA'] AS D_FGA,
       cols['D_FG_PCT'] AS D_FG_PCT,
       cols['NORMAL_FG_PCT'] AS NORMAL_FG_PCT,
       cols['PCT_PLUSMINUS'] AS PCT_PLUSMINUS,
       current_timestamp() AS bronze_loaded_at
FROM STREAM team_pt_defend_exploded;

CREATE OR REFRESH STREAMING TABLE team_clutch (
  CONSTRAINT valid_envelope EXPECT (
      coalesce(TRY_CAST(updated_at_utc AS TIMESTAMP) IS NOT NULL
      AND season RLIKE '^[0-9]{4}-[0-9]{2}$'
      AND result_set IS NOT NULL, false)
  ),
  CONSTRAINT valid_keys EXPECT (
      coalesce(TEAM_ID RLIKE '^[0-9]+$', false)
  ),
  CONSTRAINT known_franchise EXPECT (
      coalesce(TRY_CAST(TEAM_ID AS INT) BETWEEN 1610612737 AND 1610612766, true)
  ),
  CONSTRAINT wins_plus_losses_equal_games EXPECT (
      coalesce(TRY_CAST(W AS INT) + TRY_CAST(L AS INT) = TRY_CAST(GP AS INT), true)
  ),
  CONSTRAINT win_pct_matches_record EXPECT (
      coalesce(TRY_CAST(GP AS INT) = 0 OR abs(TRY_CAST(W_PCT AS DOUBLE) - TRY_CAST(W AS INT) / CAST(TRY_CAST(GP AS INT) AS DOUBLE)) <= 0.001, true)
  ),
  CONSTRAINT clutch_minutes_plausible EXPECT (
      coalesce(TRY_CAST(MIN AS DOUBLE) BETWEEN 0 AND 500, true)
  ),
  CONSTRAINT makes_not_over_attempts EXPECT (
      coalesce(TRY_CAST(FGM AS INT) <= TRY_CAST(FGA AS INT), true)
      AND coalesce(TRY_CAST(FG3M AS INT) <= TRY_CAST(FG3A AS INT), true)
      AND coalesce(TRY_CAST(FTM AS INT) <= TRY_CAST(FTA AS INT), true)
      AND coalesce(TRY_CAST(FG3M AS INT) <= TRY_CAST(FGM AS INT), true)
  ),
  CONSTRAINT rebounds_sum_to_total EXPECT (
      coalesce(TRY_CAST(OREB AS INT) + TRY_CAST(DREB AS INT) = TRY_CAST(REB AS INT), true)
  ),
  CONSTRAINT points_match_shot_chart EXPECT (
      coalesce(TRY_CAST(PTS AS INT) = 2 * TRY_CAST(FGM AS INT) + TRY_CAST(FG3M AS INT) + TRY_CAST(FTM AS INT), true)
  ),
  CONSTRAINT percentages_in_range EXPECT (
      coalesce(TRY_CAST(FG_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(FG3_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(FT_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
      AND coalesce(TRY_CAST(W_PCT AS DOUBLE) BETWEEN 0 AND 1, true)
  ),
  CONSTRAINT decimal_counters_parse EXPECT (
      coalesce(TOV IS NULL OR TRY_CAST(TRY_CAST(TOV AS DOUBLE) AS INT) IS NOT NULL, false)
      AND coalesce(PLUS_MINUS IS NULL OR TRY_CAST(TRY_CAST(PLUS_MINUS AS DOUBLE) AS INT) IS NOT NULL, false)
  )
)
COMMENT 'LeagueDashTeamClutch (Last 5 Minutes, +/-5) — end of game performance season to date'
AS WITH team_clutch_exploded AS (
  SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version,
         rs.name AS result_set,
         map_from_arrays(rs.headers, r) AS cols
  FROM STREAM read_files('/Volumes/nba/bronze/landing/team_clutch/',
                  format => 'json', multiLine => true)
  LATERAL VIEW explode(payload.resultSets) AS rs
  LATERAL VIEW explode(rs.rowSet)          AS r
)
SELECT endpoint, season, params, fetched_at_utc, updated_at_utc, nba_api_version, result_set,
       cols['TEAM_ID'] AS TEAM_ID,
       cols['TEAM_NAME'] AS TEAM_NAME,
       cols['GP'] AS GP,
       cols['W'] AS W,
       cols['L'] AS L,
       cols['W_PCT'] AS W_PCT,
       cols['MIN'] AS MIN,
       cols['FGM'] AS FGM,
       cols['FGA'] AS FGA,
       cols['FG_PCT'] AS FG_PCT,
       cols['FG3M'] AS FG3M,
       cols['FG3A'] AS FG3A,
       cols['FG3_PCT'] AS FG3_PCT,
       cols['FTM'] AS FTM,
       cols['FTA'] AS FTA,
       cols['FT_PCT'] AS FT_PCT,
       cols['OREB'] AS OREB,
       cols['DREB'] AS DREB,
       cols['REB'] AS REB,
       cols['AST'] AS AST,
       cols['TOV'] AS TOV,
       cols['STL'] AS STL,
       cols['BLK'] AS BLK,
       cols['BLKA'] AS BLKA,
       cols['PF'] AS PF,
       cols['PFD'] AS PFD,
       cols['PTS'] AS PTS,
       cols['PLUS_MINUS'] AS PLUS_MINUS,
       cols['GP_RANK'] AS GP_RANK,
       cols['W_RANK'] AS W_RANK,
       cols['L_RANK'] AS L_RANK,
       cols['W_PCT_RANK'] AS W_PCT_RANK,
       cols['MIN_RANK'] AS MIN_RANK,
       cols['FGM_RANK'] AS FGM_RANK,
       cols['FGA_RANK'] AS FGA_RANK,
       cols['FG_PCT_RANK'] AS FG_PCT_RANK,
       cols['FG3M_RANK'] AS FG3M_RANK,
       cols['FG3A_RANK'] AS FG3A_RANK,
       cols['FG3_PCT_RANK'] AS FG3_PCT_RANK,
       cols['FTM_RANK'] AS FTM_RANK,
       cols['FTA_RANK'] AS FTA_RANK,
       cols['FT_PCT_RANK'] AS FT_PCT_RANK,
       cols['OREB_RANK'] AS OREB_RANK,
       cols['DREB_RANK'] AS DREB_RANK,
       cols['REB_RANK'] AS REB_RANK,
       cols['AST_RANK'] AS AST_RANK,
       cols['TOV_RANK'] AS TOV_RANK,
       cols['STL_RANK'] AS STL_RANK,
       cols['BLK_RANK'] AS BLK_RANK,
       cols['BLKA_RANK'] AS BLKA_RANK,
       cols['PF_RANK'] AS PF_RANK,
       cols['PFD_RANK'] AS PFD_RANK,
       cols['PTS_RANK'] AS PTS_RANK,
       cols['PLUS_MINUS_RANK'] AS PLUS_MINUS_RANK,
       current_timestamp() AS bronze_loaded_at
FROM STREAM team_clutch_exploded;