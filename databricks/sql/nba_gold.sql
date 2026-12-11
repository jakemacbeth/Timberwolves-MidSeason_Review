

CREATE OR REPLACE VIEW nba.gold.player_aggs (
  season,
  player_id,
  player_name,
  team_id       COMMENT 'Current team from player_index. 0 means unsigned / free agent.',
  team_name,
  position,
  height        COMMENT 'STRING, feet-inches, e.g. "6-11".',
  weight        COMMENT 'Pounds.',
  draft_year,
  draft_round,
  draft_number,
  games_played  COMMENT 'Appearances, not team games. A DNP is an absent row.',
  min_pg, pts_pg, reb_pg, oreb_pg, dreb_pg, ast_pg, stl_pg, blk_pg,
  tov_pg, pf_pg, plus_minus_pg,
  fgm_pg, fga_pg, fg3m_pg, fg3a_pg, ftm_pg, fta_pg,
  fg_pct        COMMENT 'sum(fgm)/sum(fga) across the season, not the average of per-game pct.',
  fg3_pct       COMMENT 'sum(fg3m)/sum(fg3a) across the season.',
  ft_pct        COMMENT 'sum(ftm)/sum(fta) across the season.',
  off_rating, def_rating, net_rating,
  ts_pct, efg_pct, usg_pct, ast_pct, reb_pct, pace, pie,
  games_through COMMENT 'Date of the most recent game included.',
  data_as_of    COMMENT 'silver_loaded_at of the rows behind these averages.'
)
COMMENT 'Player x season per-game averages with roster attributes. Regular season only.'
AS
WITH player_game AS (
  SELECT pb.*
  FROM nba.silver.player_boxscores pb
  JOIN nba.silver.games g ON pb.game_id = g.game_id
  WHERE g.season_type = 'regular'
),
agg AS (
  SELECT
    season,
    player_id,
    count(*)                                        AS games_played,
    avg(minutes)                                    AS min_pg,
    avg(pts)                                        AS pts_pg,
    avg(reb)                                        AS reb_pg,
    avg(oreb)                                       AS oreb_pg,
    avg(dreb)                                       AS dreb_pg,
    avg(ast)                                        AS ast_pg,
    avg(stl)                                        AS stl_pg,
    avg(blk)                                        AS blk_pg,
    avg(tov)                                        AS tov_pg,
    avg(pf)                                         AS pf_pg,
    avg(plus_minus)                                 AS plus_minus_pg,
    avg(fgm)                                        AS fgm_pg,
    avg(fga)                                        AS fga_pg,
    avg(fg3m)                                       AS fg3m_pg,
    avg(fg3a)                                       AS fg3a_pg,
    avg(ftm)                                        AS ftm_pg,
    avg(fta)                                        AS fta_pg,
    sum(fgm)  / nullif(sum(fga),  0)                AS fg_pct,
    sum(fg3m) / nullif(sum(fg3a), 0)                AS fg3_pct,
    sum(ftm)  / nullif(sum(fta),  0)                AS ft_pct,
    -- Advanced rates are already per-possession; minute-weighting them keeps
    -- a 3-minute appearance from counting as much as a 38-minute start.
    sum(off_rating * minutes) / nullif(sum(minutes), 0) AS off_rating,
    sum(def_rating * minutes) / nullif(sum(minutes), 0) AS def_rating,
    sum(net_rating * minutes) / nullif(sum(minutes), 0) AS net_rating,
    sum(ts_pct    * minutes) / nullif(sum(minutes), 0)  AS ts_pct,
    sum(efg_pct   * minutes) / nullif(sum(minutes), 0)  AS efg_pct,
    sum(usg_pct   * minutes) / nullif(sum(minutes), 0)  AS usg_pct,
    sum(ast_pct   * minutes) / nullif(sum(minutes), 0)  AS ast_pct,
    sum(reb_pct   * minutes) / nullif(sum(minutes), 0)  AS reb_pct,
    avg(pace)                                           AS pace,
    avg(pie)                                            AS pie,
    max(game_date)                                      AS games_through,
    min(silver_loaded_at)                               AS data_as_of
  FROM player_game
  GROUP BY season, player_id
)
SELECT
  a.season,
  a.player_id,
  p.player_name,
  p.team_id,
  td.team_name,
  p.position,
  p.height,
  p.weight,
  p.draft_year,
  p.draft_round,
  p.draft_number,
  a.games_played,
  round(a.min_pg,        1) AS min_pg,
  round(a.pts_pg,        1) AS pts_pg,
  round(a.reb_pg,        1) AS reb_pg,
  round(a.oreb_pg,       1) AS oreb_pg,
  round(a.dreb_pg,       1) AS dreb_pg,
  round(a.ast_pg,        1) AS ast_pg,
  round(a.stl_pg,        1) AS stl_pg,
  round(a.blk_pg,        1) AS blk_pg,
  round(a.tov_pg,        1) AS tov_pg,
  round(a.pf_pg,         1) AS pf_pg,
  round(a.plus_minus_pg, 1) AS plus_minus_pg,
  round(a.fgm_pg,        1) AS fgm_pg,
  round(a.fga_pg,        1) AS fga_pg,
  round(a.fg3m_pg,       1) AS fg3m_pg,
  round(a.fg3a_pg,       1) AS fg3a_pg,
  round(a.ftm_pg,        1) AS ftm_pg,
  round(a.fta_pg,        1) AS fta_pg,
  round(a.fg_pct,        3) AS fg_pct,
  round(a.fg3_pct,       3) AS fg3_pct,
  round(a.ft_pct,        3) AS ft_pct,
  round(a.off_rating,    1) AS off_rating,
  round(a.def_rating,    1) AS def_rating,
  round(a.net_rating,    1) AS net_rating,
  round(a.ts_pct,        3) AS ts_pct,
  round(a.efg_pct,       3) AS efg_pct,
  round(a.usg_pct,       3) AS usg_pct,
  round(a.ast_pct,       3) AS ast_pct,
  round(a.reb_pct,       3) AS reb_pct,
  round(a.pace,          1) AS pace,
  round(a.pie,           3) AS pie,
  a.games_through,
  a.data_as_of
FROM agg a
LEFT JOIN nba.silver.player_index p
  ON a.season = p.season AND a.player_id = p.player_id
LEFT JOIN nba.silver.team_descriptions td
  ON p.season = td.season AND p.team_id = td.team_id;


CREATE OR REPLACE VIEW nba.gold.team_aggs (
  season,
  team_id,
  team_name,
  team_abbreviation,
  conference,
  division,
  games_played,
  wins, losses,
  win_pct,
  pts_pg, opp_pts_pg, point_diff_pg,
  reb_pg, oreb_pg, dreb_pg, ast_pg, stl_pg, blk_pg, tov_pg, pf_pg,
  fgm_pg, fga_pg, fg3m_pg, fg3a_pg, ftm_pg, fta_pg,
  fg_pct        COMMENT 'sum(fgm)/sum(fga) across the season, not the average of per-game pct.',
  fg3_pct       COMMENT 'sum(fg3m)/sum(fg3a) across the season.',
  ft_pct        COMMENT 'sum(ftm)/sum(fta) across the season.',
  off_rating, def_rating, net_rating,
  ts_pct, ast_pct, ast_to, ast_ratio, oreb_pct, dreb_pct, reb_pct,
  tm_tov_pct, pace, poss_pg, pie,
  games_through COMMENT 'Date of the most recent game included.',
  data_as_of    COMMENT 'silver_loaded_at of the rows behind these averages.'
)
COMMENT 'Team x season per-game averages with conference and division. Regular season only.'
AS
WITH team_game AS (
  SELECT tb.*, opp.pts AS opp_pts
  FROM nba.silver.team_boxscores tb
  JOIN nba.silver.games g ON tb.game_id = g.game_id
  LEFT JOIN nba.silver.team_boxscores opp
    ON tb.game_id = opp.game_id AND tb.team_id <> opp.team_id
  WHERE g.season_type = 'regular'
),
agg AS (
  SELECT
    season,
    team_id,
    count(*)                                          AS games_played,
    sum(CASE WHEN wl = 'W' THEN 1 ELSE 0 END)         AS wins,
    sum(CASE WHEN wl = 'L' THEN 1 ELSE 0 END)         AS losses,
    avg(pts)                                          AS pts_pg,
    avg(opp_pts)                                      AS opp_pts_pg,
    avg(reb)                                          AS reb_pg,
    avg(oreb)                                         AS oreb_pg,
    avg(dreb)                                         AS dreb_pg,
    avg(ast)                                          AS ast_pg,
    avg(stl)                                          AS stl_pg,
    avg(blk)                                          AS blk_pg,
    avg(tov)                                          AS tov_pg,
    avg(pf)                                           AS pf_pg,
    avg(fgm)                                          AS fgm_pg,
    avg(fga)                                          AS fga_pg,
    avg(fg3m)                                         AS fg3m_pg,
    avg(fg3a)                                         AS fg3a_pg,
    avg(ftm)                                          AS ftm_pg,
    avg(fta)                                          AS fta_pg,
    sum(fgm)  / nullif(sum(fga),  0)                  AS fg_pct,
    sum(fg3m) / nullif(sum(fg3a), 0)                  AS fg3_pct,
    sum(ftm)  / nullif(sum(fta),  0)                  AS ft_pct,
    -- Team ratings are already per-100-possessions and every team row covers
    -- a full game, so a plain average is correct here.
    avg(off_rating)                                   AS off_rating,
    avg(def_rating)                                   AS def_rating,
    avg(net_rating)                                   AS net_rating,
    avg(ts_pct)                                       AS ts_pct,
    avg(ast_pct)                                      AS ast_pct,
    avg(ast_to)                                       AS ast_to,
    avg(ast_ratio)                                    AS ast_ratio,
    avg(oreb_pct)                                     AS oreb_pct,
    avg(dreb_pct)                                     AS dreb_pct,
    avg(reb_pct)                                      AS reb_pct,
    avg(tm_tov_pct)                                   AS tm_tov_pct,
    avg(pace)                                         AS pace,
    avg(poss)                                         AS poss_pg,
    avg(pie)                                          AS pie,
    max(game_date)                                    AS games_through,
    min(silver_loaded_at)                             AS data_as_of
  FROM team_game
  GROUP BY season, team_id
)
SELECT
  a.season,
  a.team_id,
  td.team_name,
  td.team_abbreviation,
  td.conference,
  td.division,
  a.games_played,
  a.wins,
  a.losses,
  round(a.wins / nullif(a.games_played, 0), 3)        AS win_pct,
  round(a.pts_pg,                        1)           AS pts_pg,
  round(a.opp_pts_pg,                    1)           AS opp_pts_pg,
  round(a.pts_pg - a.opp_pts_pg,         1)           AS point_diff_pg,
  round(a.reb_pg,       1) AS reb_pg,
  round(a.oreb_pg,      1) AS oreb_pg,
  round(a.dreb_pg,      1) AS dreb_pg,
  round(a.ast_pg,       1) AS ast_pg,
  round(a.stl_pg,       1) AS stl_pg,
  round(a.blk_pg,       1) AS blk_pg,
  round(a.tov_pg,       1) AS tov_pg,
  round(a.pf_pg,        1) AS pf_pg,
  round(a.fgm_pg,       1) AS fgm_pg,
  round(a.fga_pg,       1) AS fga_pg,
  round(a.fg3m_pg,      1) AS fg3m_pg,
  round(a.fg3a_pg,      1) AS fg3a_pg,
  round(a.ftm_pg,       1) AS ftm_pg,
  round(a.fta_pg,       1) AS fta_pg,
  round(a.fg_pct,       3) AS fg_pct,
  round(a.fg3_pct,      3) AS fg3_pct,
  round(a.ft_pct,       3) AS ft_pct,
  round(a.off_rating,   1) AS off_rating,
  round(a.def_rating,   1) AS def_rating,
  round(a.net_rating,   1) AS net_rating,
  round(a.ts_pct,       3) AS ts_pct,
  round(a.ast_pct,      3) AS ast_pct,
  round(a.ast_to,       2) AS ast_to,
  round(a.ast_ratio,    1) AS ast_ratio,
  round(a.oreb_pct,     3) AS oreb_pct,
  round(a.dreb_pct,     3) AS dreb_pct,
  round(a.reb_pct,      3) AS reb_pct,
  round(a.tm_tov_pct,   3) AS tm_tov_pct,
  round(a.pace,         1) AS pace,
  round(a.poss_pg,      1) AS poss_pg,
  round(a.pie,          3) AS pie,
  a.games_through,
  a.data_as_of
FROM agg a
LEFT JOIN nba.silver.team_descriptions td
  ON a.season = td.season AND a.team_id = td.team_id;


CREATE OR REPLACE TABLE nba.gold.pregame_report_teams (
  season                 STRING NOT NULL,
  team_id                STRING NOT NULL,
  team_name              STRING,
  team_abbreviation      STRING,
  conference             STRING,
  division               STRING,

  -- record and scoring
  games_played           INT,
  wins                   INT,
  losses                 INT,
  win_pct                DOUBLE,
  pts_pg                 DOUBLE,
  opp_pts_pg             DOUBLE,
  point_diff_pg          DOUBLE,

  -- team box score averages
  reb_pg                 DOUBLE,
  oreb_pg                DOUBLE,
  dreb_pg                DOUBLE,
  ast_pg                 DOUBLE,
  stl_pg                 DOUBLE,
  blk_pg                 DOUBLE,
  tov_pg                 DOUBLE,
  fg_pct                 DOUBLE,
  fg3m_pg                DOUBLE COMMENT 'Threes made per game.',
  fg3a_pg                DOUBLE,
  fg3_pct                DOUBLE,
  ft_pct                 DOUBLE,
  off_rating             DOUBLE,
  def_rating             DOUBLE,
  net_rating             DOUBLE,
  pace                   DOUBLE,
  tm_tov_pct             DOUBLE,

  -- situational season records, from win_stats
  home_wins              INT,
  home_losses            INT,
  road_wins              INT,
  road_losses            INT,
  wins_scoring_100       INT,
  losses_scoring_100     INT,
  wins_opp_scoring_100   INT,
  losses_opp_scoring_100 INT,
  wins_close             INT COMMENT 'Decided by three points or fewer.',
  losses_close           INT,
  wins_blowout           INT COMMENT 'Decided by ten points or more.',
  losses_blowout         INT,
  wins_leading_fg_pct    INT,
  losses_leading_fg_pct  INT,
  wins_leading_reb       INT,
  losses_leading_reb     INT,
  wins_fewer_tov         INT,
  losses_fewer_tov       INT,

  -- shot profile, from team_season_stats
  restricted_area_fga      INT,
  restricted_area_fg_pct   DOUBLE,
  paint_non_ra_fga         INT,
  paint_non_ra_fg_pct      DOUBLE,
  mid_range_fga            INT,
  mid_range_fg_pct         DOUBLE,
  corner_3_fga             INT,
  corner_3_fg_pct          DOUBLE,
  above_the_break_3_fga    INT,
  above_the_break_3_fg_pct DOUBLE,

  -- defense and opponent profile, from team_season_stats
  d_fg_pct               DOUBLE,
  normal_fg_pct          DOUBLE,
  d_shooting_diff        DOUBLE COMMENT 'd_fg_pct - normal_fg_pct. NEGATIVE is good defense.',
  fg3a_frequency_opp     DOUBLE COMMENT 'Share of opponent attempts that are threes.',
  fg3_pct_opp            DOUBLE,
  efg_pct_opp            DOUBLE,

  -- clutch, from team_season_stats
  w_clutch               INT COMMENT 'Last 5 minutes, margin within 5.',
  l_clutch               INT,
  fg_pct_clutch          DOUBLE,
  pts_clutch             INT,
  plus_minus_clutch      INT,

  games_through          DATE COMMENT 'Date of the most recent game included.',
  data_as_of             TIMESTAMP COMMENT 'silver_loaded_at of the rows behind these averages.',
  report_generated_at    TIMESTAMP COMMENT 'When this snapshot was written.',
  CONSTRAINT pk_pregame_report_teams PRIMARY KEY (season, team_id),
  CONSTRAINT fk_pregame_report_teams FOREIGN KEY (season, team_id)
    REFERENCES nba.silver.team_descriptions (season, team_id)
)
COMMENT 'Team scouting profile: averages, situational records, shot and defensive profile. One row per team per season, current only.';

INSERT INTO nba.gold.pregame_report_teams
WITH situational AS (
  SELECT
    tb.season,
    tb.team_id,
    sum(CASE WHEN tb.is_home     AND tb.wl = 'W' THEN 1 ELSE 0 END) AS home_wins,
    sum(CASE WHEN tb.is_home     AND tb.wl = 'L' THEN 1 ELSE 0 END) AS home_losses,
    sum(CASE WHEN NOT tb.is_home AND tb.wl = 'W' THEN 1 ELSE 0 END) AS road_wins,
    sum(CASE WHEN NOT tb.is_home AND tb.wl = 'L' THEN 1 ELSE 0 END) AS road_losses
  FROM nba.silver.team_boxscores tb
  JOIN nba.silver.games g ON tb.game_id = g.game_id
  WHERE g.season_type = 'regular'
  GROUP BY tb.season, tb.team_id
)
SELECT
  t.season,
  t.team_id,
  t.team_name,
  t.team_abbreviation,
  t.conference,
  t.division,

  CAST(t.games_played AS INT),
  CAST(t.wins AS INT),
  CAST(t.losses AS INT),
  t.win_pct,
  t.pts_pg,
  t.opp_pts_pg,
  t.point_diff_pg,

  t.reb_pg,
  t.oreb_pg,
  t.dreb_pg,
  t.ast_pg,
  t.stl_pg,
  t.blk_pg,
  t.tov_pg,
  t.fg_pct,
  t.fg3m_pg,
  t.fg3a_pg,
  t.fg3_pct,
  t.ft_pct,
  t.off_rating,
  t.def_rating,
  t.net_rating,
  t.pace,
  t.tm_tov_pct,

  CAST(s.home_wins AS INT),
  CAST(s.home_losses AS INT),
  CAST(s.road_wins AS INT),
  CAST(s.road_losses AS INT),
  CAST(ws.scored_100_wins AS INT),
  CAST(ws.scored_100_losses AS INT),
  CAST(ws.opp_scored_100_wins AS INT),
  CAST(ws.opp_scored_100_losses AS INT),
  CAST(ws.margin_3_or_less_wins AS INT),
  CAST(ws.margin_3_or_less_losses AS INT),
  CAST(ws.margin_10_or_more_wins AS INT),
  CAST(ws.margin_10_or_more_losses AS INT),
  CAST(ws.led_fg_pct_wins AS INT),
  CAST(ws.led_fg_pct_losses AS INT),
  CAST(ws.led_reb_wins AS INT),
  CAST(ws.led_reb_losses AS INT),
  CAST(ws.fewer_turnovers_wins AS INT),
  CAST(ws.fewer_turnovers_losses AS INT),

  ts.restricted_area_fga,
  ts.restricted_area_fg_pct,
  ts.paint_non_ra_fga,
  ts.paint_non_ra_fg_pct,
  ts.mid_range_fga,
  ts.mid_range_fg_pct,
  ts.corner_3_fga,
  ts.corner_3_fg_pct,
  ts.above_the_break_3_fga,
  ts.above_the_break_3_fg_pct,

  ts.d_fg_pct,
  ts.normal_fg_pct,
  ts.d_shooting_diff,
  ts.fg3a_frequency_opp,
  ts.fg3_pct_opp,
  ts.efg_pct_opp,

  ts.w_clutch,
  ts.l_clutch,
  ts.fg_pct_clutch,
  ts.pts_clutch,
  ts.plus_minus_clutch,

  t.games_through,
  t.data_as_of,
  current_timestamp()                     AS report_generated_at
-- team_aggs is the spine: every team that has played a regular season game
-- gets a row even if an endpoint behind team_season_stats came back short.
FROM nba.gold.team_aggs t
LEFT JOIN situational s
  ON t.season = s.season AND t.team_id = s.team_id
LEFT JOIN nba.silver.win_stats ws
  ON t.season = ws.season AND t.team_id = ws.team_id
LEFT JOIN nba.silver.team_season_stats ts
  ON t.season = ts.season AND t.team_id = ts.team_id
WHERE t.season IS NOT NULL AND t.team_id IS NOT NULL;


CREATE OR REPLACE TABLE nba.gold.pregame_report_players (
  season                 STRING NOT NULL,
  player_id              STRING NOT NULL,
  team_id                STRING,
  player_rank            INT COMMENT 'Rank within the team by minutes per game, 1 is highest.',
  player_name            STRING,
  position               STRING,
  height                 STRING COMMENT 'STRING, feet-inches, e.g. "6-11".',
  weight                 INT,
  games_played           INT COMMENT 'Appearances, not team games. A DNP is an absent row.',
  min_pg                 DOUBLE,
  pts_pg                 DOUBLE,
  reb_pg                 DOUBLE,
  oreb_pg                DOUBLE,
  dreb_pg                DOUBLE,
  ast_pg                 DOUBLE,
  stl_pg                 DOUBLE,
  blk_pg                 DOUBLE,
  tov_pg                 DOUBLE,
  pf_pg                  DOUBLE,
  plus_minus_pg          DOUBLE,
  fgm_pg                 DOUBLE,
  fga_pg                 DOUBLE,
  fg3m_pg                DOUBLE,
  fg3a_pg                DOUBLE,
  ftm_pg                 DOUBLE,
  fta_pg                 DOUBLE,
  off_rating             DOUBLE,
  def_rating             DOUBLE,
  net_rating             DOUBLE,
  fg_pct                 DOUBLE,
  fg3_pct                DOUBLE,
  ft_pct                 DOUBLE,
  ts_pct                 DOUBLE,
  efg_pct                DOUBLE,
  usg_pct                DOUBLE,
  ast_pct                DOUBLE,
  reb_pct                DOUBLE,
  pie                    DOUBLE,
  team_name              STRING,
  team_abbreviation      STRING,
  games_through          DATE COMMENT 'Date of the most recent game included.',
  data_as_of             TIMESTAMP COMMENT 'silver_loaded_at of the rows behind these averages.',
  report_generated_at    TIMESTAMP COMMENT 'When this snapshot was written.',
  CONSTRAINT pk_pregame_report_players PRIMARY KEY (season, player_id),
  CONSTRAINT fk_pregame_report_players_player FOREIGN KEY (season, player_id)
    REFERENCES nba.silver.player_index (season, player_id),
  CONSTRAINT fk_pregame_report_players_team FOREIGN KEY (season, team_id)
    REFERENCES nba.silver.team_descriptions (season, team_id)
)
COMMENT 'Rotation players for the team scouting profile. Top ten per team by minutes per game. One row per player per season, current only.';

INSERT INTO nba.gold.pregame_report_players
WITH ranked AS (
  SELECT
    pa.*,
    row_number() OVER (
      PARTITION BY pa.season, pa.team_id ORDER BY pa.min_pg DESC NULLS LAST, pa.pts_pg DESC NULLS LAST
    ) AS player_rank
  FROM nba.gold.player_aggs pa
  WHERE pa.team_id IS NOT NULL AND pa.team_id <> '0'
)
SELECT
  r.season,
  r.player_id,
  r.team_id,
  CAST(r.player_rank AS INT),
  r.player_name,
  r.position,
  r.height,
  CAST(r.weight AS INT),
  CAST(r.games_played AS INT),
  r.min_pg,
  r.pts_pg,
  r.reb_pg,
  r.oreb_pg,
  r.dreb_pg,
  r.ast_pg,
  r.stl_pg,
  r.blk_pg,
  r.tov_pg,
  r.pf_pg,
  r.plus_minus_pg,
  r.fgm_pg,
  r.fga_pg,
  r.fg3m_pg,
  r.fg3a_pg,
  r.ftm_pg,
  r.fta_pg,
  r.off_rating,
  r.def_rating,
  r.net_rating,
  r.fg_pct,
  r.fg3_pct,
  r.ft_pct,
  r.ts_pct,
  r.efg_pct,
  r.usg_pct,
  r.ast_pct,
  r.reb_pct,
  r.pie,
  r.team_name,
  td.team_abbreviation,
  r.games_through,
  r.data_as_of,
  current_timestamp()    AS report_generated_at
FROM ranked r
LEFT JOIN nba.silver.team_descriptions td
  ON r.season = td.season AND r.team_id = td.team_id
WHERE r.player_rank <= 10;