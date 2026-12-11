#  PARAMETERS & SETUP

import os, json, time, glob, warnings
from pathlib import Path
from datetime import date, datetime, timedelta, timezone
import pandas as pd
import io
from dotenv import load_dotenv; load_dotenv()


warnings.filterwarnings("ignore")
pd.set_option("display.max_columns", 300, "display.width", 250)

# what to pull 
SEASON      = os.getenv("NBA_SEASON", "2026-27")
SEASON_TYPE = "Regular Season"        # Regular Season | Playoffs | Pre Season
LEAGUE_ID   = "00"                    # 00 = NBA
TEAM_ID     = 1610612750              # Timberwolves; None = league-wide

# incremental window
# NBA permits stat corrections for 5 days after a game; 7 gives margin.
# Set to None for a full-season backfill. Applies only to game-grain
# endpoints season aggregates are always refetched whole.
LOOKBACK_DAYS = None

# endpoint options 
PER_MODE          = "Totals"            # Totals | PerGame | Per100Possessions
MEASURE_ADVANCED  = "Advanced"
DISTANCE_RANGE    = "By Zone"           # By Zone | 5ft Range | 8ft Range
DEFENSE_CATEGORY  = "Overall"           # Overall | 3 Pointers | 2 Pointers |
                                        # Less Than 6Ft | Less Than 10Ft | Greater Than 15Ft
CLUTCH_TIME       = "Last 5 Minutes"
CLUTCH_AHEAD      = "Ahead or Behind"
CLUTCH_POINT_DIFF = "5"
CLUTCH_MEASURE    = "Base"              # Base | Advanced | Four Factors | Misc | Opponent

#  runtime 
TIMEOUT       = 120
IMPERSONATE   = "chrome120"            
RETRIES       = 2
SLEEP_S       = 1.5                    
RETRY_WAIT_S  = 20                    
NBA_API_VER   = "1.11.3"

#  paths 
VOLUME_ROOT = "/Volumes/nba/bronze/landing"
CACHE       = Path("exploration_cache"); CACHE.mkdir(exist_ok=True)
STAGING     = Path("staging");           STAGING.mkdir(exist_ok=True)

#  derived — do not edit 
MODE      = "incremental" if LOOKBACK_DAYS else "backfill"
DATE_FROM = ((date.today() - timedelta(days=LOOKBACK_DAYS)).strftime("%m/%d/%Y")
             if LOOKBACK_DAYS else "")          # NBA wants MM/DD/YYYY, not ISO
DATE_TO   = ""                                   # empty = through today
RUN_TS    = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
PARAMS    = {}                                   # name -> request params, for the envelope

#  clients
from curl_cffi import requests as curl_requests
from nba_api.library.http import NBAHTTP
from nba_api.stats.library.http import NBAStatsHTTP
NBAHTTP.set_session(curl_requests.Session(impersonate=IMPERSONATE))

from databricks.sdk import WorkspaceClient
w = WorkspaceClient()

#  HELPERS

def _cols(rs):
    """Column names, flattening NBA's two-level header (shot locations)."""
    h = rs["headers"]
    if not h or not isinstance(h[0], dict):
        return h
    cols = list(h[-1]["columnNames"])
    grp  = h[0]
    skip, span = grp.get("columnsToSkip", 0), grp.get("columnSpan", 1)
    for i, label in enumerate(grp.get("columnNames", [])):
        for j in range(span):
            k = skip + i * span + j
            if k < len(cols):
                cols[k] = f"{label}_{cols[k]}".replace(" ", "_").replace("-", "_")
    return cols


def grab(name, build, params=None, force=False, retries=None):
    """Fetch an endpoint, cache the raw payload, return {resultSet: DataFrame}."""
    retries = RETRIES if retries is None else retries
    PARAMS[name] = params or {}
    p = CACHE / f"{name}_{SEASON}.json"

    if p.exists() and not force:
        raw = json.loads(p.read_text());
    else:
        for attempt in range(retries + 1):
            try:
                t0 = time.time(); raw = build().get_dict()
                p.write_text(json.dumps(raw))
                time.sleep(SLEEP_S); break
            except Exception as e:
                if attempt == retries:
                    return {}
                time.sleep(RETRY_WAIT_S)

    sets = raw.get("resultSets", raw.get("resultSet", []))
    if isinstance(sets, dict): sets = [sets]
    return {rs["name"]: pd.DataFrame(rs["rowSet"], columns=_cols(rs)) for rs in sets}


def player_game_logs(season=None, stype=None, measure=None, per_mode=None,
                     date_from=None, date_to=None, timeout=None):
    """nba_api 1.11.3's PlayerGameLogs sends 'OpponentTeamID'; the API wants 'OppTeamID'."""
    params = {
        "DateFrom": DATE_FROM if date_from is None else date_from,
        "DateTo":   DATE_TO   if date_to   is None else date_to,
        "GameSegment": "", "LastNGames": "", "LeagueID": LEAGUE_ID, "Location": "",
        "MeasureType": measure  or MEASURE_ADVANCED,
        "Month": "", "OppTeamID": "", "Outcome": "", "PORound": "",
        "PerMode": per_mode or PER_MODE,
        "Period": "", "PlayerID": "",
        "Season": season or SEASON,
        "SeasonSegment": "",
        "SeasonType": stype or SEASON_TYPE,
        "ShotClockRange": "", "TeamID": "", "VsConference": "", "VsDivision": "",
    }
    return NBAStatsHTTP().send_api_request(endpoint="playergamelogs",
                                           parameters=params,
                                           timeout=timeout or TIMEOUT)

def normalize(raw):
    """resultSets as a list, headers as plain strings — uniform across endpoints."""
    sets = raw.get("resultSets", raw.get("resultSet", []))
    if isinstance(sets, dict):
        sets = [sets]
    return {**raw, "resultSets": [{"name": rs["name"],
                                   "headers": _cols(rs),     
                                   "rowSet": rs["rowSet"]}
                                  for rs in sets]}

#  EXTRACT

from nba_api.stats.endpoints import (LeagueGameLog, TeamGameLogs, PlayerIndex,
                                     LeagueDashTeamShotLocations, LeagueDashOppPtShot,
                                     LeagueDashPtTeamDefend, LeagueDashTeamClutch,
                                     LeagueStandingsV3)
D = {}

# ── game grain — windowed by DATE_FROM / DATE_TO ──────────────────────
D["team_trad"]      = grab("team_trad", lambda: LeagueGameLog(                      # teambox traditional
                          player_or_team_abbreviation="T", season=SEASON,
                          season_type_all_star=SEASON_TYPE,
                          date_from_nullable=DATE_FROM, date_to_nullable=DATE_TO,
                          timeout=TIMEOUT),
                          {"Season": SEASON, "SeasonType": SEASON_TYPE, "PlayerOrTeam": "T",
                           "DateFrom": DATE_FROM, "DateTo": DATE_TO, "mode": MODE})

D["team_adv"]       = grab("team_adv", lambda: TeamGameLogs(                        # ratings, pace, ts_pct
                          season_nullable=SEASON, season_type_nullable=SEASON_TYPE,
                          measure_type_player_game_logs_nullable=MEASURE_ADVANCED,
                          date_from_nullable=DATE_FROM, date_to_nullable=DATE_TO,
                          timeout=TIMEOUT),
                          {"Season": SEASON, "SeasonType": SEASON_TYPE,
                           "MeasureType": MEASURE_ADVANCED,
                           "DateFrom": DATE_FROM, "DateTo": DATE_TO, "mode": MODE})

D["player_trad"]    = grab("player_trad", lambda: LeagueGameLog(                    # playerbox traditional
                          player_or_team_abbreviation="P", season=SEASON,
                          season_type_all_star=SEASON_TYPE,
                          date_from_nullable=DATE_FROM, date_to_nullable=DATE_TO,
                          timeout=TIMEOUT),
                          {"Season": SEASON, "SeasonType": SEASON_TYPE, "PlayerOrTeam": "P",
                           "DateFrom": DATE_FROM, "DateTo": DATE_TO, "mode": MODE})

D["player_adv"]     = grab("player_adv", lambda: player_game_logs(),                # patched: OppTeamID
                          {"Season": SEASON, "SeasonType": SEASON_TYPE,
                           "MeasureType": MEASURE_ADVANCED,
                           "DateFrom": DATE_FROM, "DateTo": DATE_TO, "mode": MODE})

# ── season aggregates — always full; a date filter changes the meaning ─
D["player_index"]   = grab("player_index", lambda: PlayerIndex(                     # dim_players
                          season=SEASON, league_id=LEAGUE_ID, timeout=TIMEOUT),
                          {"Season": SEASON, "LeagueID": LEAGUE_ID})

D["standings"]      = grab("standings", lambda: LeagueStandingsV3(                  # dim_teams conf/div + records
                          season=SEASON, league_id=LEAGUE_ID,
                          season_type=SEASON_TYPE, timeout=TIMEOUT),
                          {"Season": SEASON, "SeasonType": SEASON_TYPE, "LeagueID": LEAGUE_ID})

D["team_shot_loc"]  = grab("team_shot_loc", lambda: LeagueDashTeamShotLocations(    # shooting by court zone
                          season=SEASON, season_type_all_star=SEASON_TYPE,
                          distance_range=DISTANCE_RANGE, per_mode_detailed=PER_MODE,
                          timeout=TIMEOUT),
                          {"Season": SEASON, "SeasonType": SEASON_TYPE,
                           "DistanceRange": DISTANCE_RANGE, "PerMode": PER_MODE})

D["opp_pt_shot"]    = grab("opp_pt_shot", lambda: LeagueDashOppPtShot(              # shots a defense concedes
                          season=SEASON, season_type_all_star=SEASON_TYPE,
                          per_mode_simple=PER_MODE, timeout=TIMEOUT),
                          {"Season": SEASON, "SeasonType": SEASON_TYPE, "PerMode": PER_MODE})

D["team_pt_defend"] = grab("team_pt_defend", lambda: LeagueDashPtTeamDefend(        # defensive tracking
                          season=SEASON, season_type_all_star=SEASON_TYPE,
                          defense_category=DEFENSE_CATEGORY, per_mode_simple=PER_MODE,
                          timeout=TIMEOUT),
                          {"Season": SEASON, "SeasonType": SEASON_TYPE,
                           "DefenseCategory": DEFENSE_CATEGORY, "PerMode": PER_MODE})

D["team_clutch"]    = grab("team_clutch", lambda: LeagueDashTeamClutch(             # clutch-time performance
                          season=SEASON, season_type_all_star=SEASON_TYPE,
                          clutch_time=CLUTCH_TIME, ahead_behind=CLUTCH_AHEAD,
                          point_diff=CLUTCH_POINT_DIFF,
                          measure_type_detailed_defense=CLUTCH_MEASURE,
                          per_mode_detailed=PER_MODE, timeout=TIMEOUT),
                          {"Season": SEASON, "SeasonType": SEASON_TYPE,
                           "ClutchTime": CLUTCH_TIME, "AheadBehind": CLUTCH_AHEAD,
                           "PointDiff": CLUTCH_POINT_DIFF, "MeasureType": CLUTCH_MEASURE})

if MODE == "incremental":
    n = len(D["team_trad"].get("LeagueGameLog", []))
    assert n > 0, f"window {DATE_FROM} -> today returned no games; check date format"

#  LAND

def land(name):
    p = CACHE / f"{name}_{SEASON}.json"
    if not p.exists():
        print(f"[SKIP] {name}: no cached payload")
        return False

    raw = json.loads(p.read_text())
    if not raw.get("resultSets") and not raw.get("resultSet"):
        print(f"[SKIP] {name}: payload has no resultSets")
        return False

    env = {
        "endpoint":        name,
        "params":          PARAMS.get(name, {}),
        "season":          SEASON,
        "fetched_at_utc":  datetime.fromtimestamp(p.stat().st_mtime, timezone.utc).isoformat(),
        "updated_at_utc":  datetime.now(timezone.utc).isoformat(),
        "nba_api_version": NBA_API_VER,
        "payload":         normalize(raw),
    }

    blob = json.dumps(env).encode("utf-8")
    dest = f"{VOLUME_ROOT}/{name}/{name}_{SEASON}_{RUN_TS}.json"
    w.files.upload(dest, io.BytesIO(blob), overwrite=True)
    print(f"[OK]   {name}: {len(blob):,} bytes -> {dest}")
    return True


landed  = [n for n in D if land(n)]
missing = [n for n in D if n not in landed]
print(f"\nlanded {len(landed)}/{len(D)}")
if missing:
    raise RuntimeError(f"did not land: {', '.join(missing)}")