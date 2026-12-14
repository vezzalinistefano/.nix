# Grafana dashboard "Health cross-check": the three sources on one time axis,
# one row per question, so a spike in one can be read against the others
# (blood pressure from OMRON, recovery from the Garmin watch, load from the
# rides). Default home dashboard of the health Grafana (modules/health-hub).
let
  ds = {
    type = "influxdb";
    uid = "garmin_influxdb";
  };
  # One timeseries panel, full width, one InfluxQL query per series
  panel = id: y: title: unit: queries: {
    inherit id title;
    type = "timeseries";
    datasource = ds;
    gridPos = {
      x = 0;
      inherit y;
      w = 24;
      h = 7;
    };
    fieldConfig.defaults = {
      inherit unit;
      custom = {
        spanNulls = true;
        pointSize = 5;
        showPoints = "always";
        lineInterpolation = "smooth";
      };
    };
    options.tooltip.mode = "multi";
    targets = builtins.genList (
      i:
      let
        q = builtins.elemAt queries i;
      in
      {
        refId = builtins.substring i 1 "ABCDEFGH";
        datasource = ds;
        rawQuery = true;
        resultFormat = "time_series";
        query = q.query;
        alias = q.alias;
      }
    ) (builtins.length queries);
  };
  daily =
    field: measurement:
    ''SELECT mean("${field}") FROM "${measurement}" WHERE $timeFilter GROUP BY time(1d) fill(none)'';
in
{
  uid = "health-cross-check";
  title = "Health cross-check";
  tags = [ "health" ];
  timezone = "browser";
  schemaVersion = 39;
  editable = false;
  time = {
    from = "now-90d";
    to = "now";
  };
  panels = [
    (panel 1 0 "Blood pressure, mmHg (OMRON, daily mean)" "none" [
      {
        query = daily "Systolic" "BloodPressure";
        alias = "systolic";
      }
      {
        query = daily "Diastolic" "BloodPressure";
        alias = "diastolic";
      }
    ])
    (panel 2 7 "Recovery: overnight HRV and resting HR (Garmin)" "none" [
      {
        query = daily "avgOvernightHrv" "SleepSummary";
        alias = "HRV ms";
      }
      {
        query = daily "restingHeartRate" "DailyStats";
        alias = "resting HR";
      }
    ])
    (panel 3 14 "Sleep (Garmin)" "none" [
      {
        query = ''SELECT mean("sleepTimeSeconds") / 3600 FROM "SleepSummary" WHERE $timeFilter GROUP BY time(1d) fill(none)'';
        alias = "hours";
      }
      {
        query = daily "sleepScore" "SleepSummary";
        alias = "score";
      }
      {
        query = daily "bodyBatteryAtWakeTime" "DailyStats";
        alias = "Body Battery at wake";
      }
    ])
    (panel 4 21 "Training load (rides, incl. TrainerDay via Garmin)" "none" [
      {
        query = daily "dailyTrainingLoadAcute" "TrainingStatus";
        alias = "acute";
      }
      {
        query = daily "dailyTrainingLoadChronic" "TrainingStatus";
        alias = "chronic";
      }
      {
        query = ''SELECT mean("dailyAcuteChronicWorkloadRatio") * 100 FROM "TrainingStatus" WHERE $timeFilter GROUP BY time(1d) fill(none)'';
        alias = "ACWR x100";
      }
    ])
    (panel 5 28 "Stress and weight" "none" [
      {
        query = ''SELECT mean("highStressDuration") / 60 FROM "DailyStats" WHERE $timeFilter GROUP BY time(1d) fill(none)'';
        alias = "high stress min";
      }
      {
        query = ''SELECT mean("weight") / 1000 FROM "BodyComposition" WHERE $timeFilter GROUP BY time(1d) fill(none)'';
        alias = "weight kg";
      }
    ])
  ];
}
