-- ============================================
-- MATERIALIZED TABLE INITIAL CREATION
-- Creates mv_* tables from vw_* views
-- Run after mv_views.sql and data load
-- ============================================

-- Refresh log table to track materialization timestamps
CREATE TABLE IF NOT EXISTS mv_refresh_log (
    table_name TEXT PRIMARY KEY,
    refreshed_at TEXT,
    row_count INTEGER
);

-- --------------------------------------------
-- mv_nutrient_per_serving
-- All nutrients scaled to serving sizes
-- --------------------------------------------
DROP TABLE IF EXISTS mv_nutrient_per_serving;

CREATE TABLE mv_nutrient_per_serving AS
SELECT * FROM vw_nutrient_per_serving;

CREATE INDEX idx_mv_nps_ndb ON mv_nutrient_per_serving(NDB_No);
CREATE INDEX idx_mv_nps_nutr ON mv_nutrient_per_serving(Nutr_No);
CREATE INDEX idx_mv_nps_tagname ON mv_nutrient_per_serving(Tagname);
CREATE INDEX idx_mv_nps_per_serving ON mv_nutrient_per_serving(per_serving);

INSERT OR REPLACE INTO mv_refresh_log
VALUES ('mv_nutrient_per_serving', datetime('now'), (SELECT COUNT(*) FROM mv_nutrient_per_serving));

-- --------------------------------------------
-- mv_macro_pct
-- Macronutrient percentages of total calories
-- --------------------------------------------
DROP TABLE IF EXISTS mv_macro_pct;

CREATE TABLE mv_macro_pct AS
SELECT * FROM vw_macro_pct;

CREATE INDEX idx_mv_macro_ndb ON mv_macro_pct(NDB_No);
CREATE INDEX idx_mv_macro_grp ON mv_macro_pct(FdGrp_Cd);
CREATE INDEX idx_mv_macro_protein_pct ON mv_macro_pct(protein_pct DESC);
CREATE INDEX idx_mv_macro_fat_pct ON mv_macro_pct(fat_pct DESC);
CREATE INDEX idx_mv_macro_carbs_pct ON mv_macro_pct(carbs_pct DESC);
CREATE INDEX idx_mv_macro_calories ON mv_macro_pct(calories DESC);

INSERT OR REPLACE INTO mv_refresh_log
VALUES ('mv_macro_pct', datetime('now'), (SELECT COUNT(*) FROM mv_macro_pct));

-- --------------------------------------------
-- mv_protein_density
-- Protein per calorie with rankings
-- --------------------------------------------
DROP TABLE IF EXISTS mv_protein_density;

CREATE TABLE mv_protein_density AS
SELECT
    *,
    RANK() OVER (ORDER BY protein_per_cal DESC) AS overall_rank,
    RANK() OVER (PARTITION BY FdGrp_Cd ORDER BY protein_per_cal DESC) AS group_rank
FROM vw_protein_density;

CREATE INDEX idx_mv_pd_ndb ON mv_protein_density(NDB_No);
CREATE INDEX idx_mv_pd_density ON mv_protein_density(protein_per_cal DESC);
CREATE INDEX idx_mv_pd_overall_rank ON mv_protein_density(overall_rank);
CREATE INDEX idx_mv_pd_grp_rank ON mv_protein_density(FdGrp_Cd, group_rank);

INSERT OR REPLACE INTO mv_refresh_log
VALUES ('mv_protein_density', datetime('now'), (SELECT COUNT(*) FROM mv_protein_density));

-- --------------------------------------------
-- mv_micronutrient_density
-- Key minerals/vitamins per 100 calories
-- --------------------------------------------
DROP TABLE IF EXISTS mv_micronutrient_density;

CREATE TABLE mv_micronutrient_density AS
SELECT * FROM vw_micronutrient_density;

CREATE INDEX idx_mv_micro_ndb ON mv_micronutrient_density(NDB_No);
CREATE INDEX idx_mv_micro_grp ON mv_micronutrient_density(FdGrp_Cd);
CREATE INDEX idx_mv_micro_calcium ON mv_micronutrient_density(calcium_per_100cal DESC);
CREATE INDEX idx_mv_micro_iron ON mv_micronutrient_density(iron_per_100cal DESC);
CREATE INDEX idx_mv_micro_potassium ON mv_micronutrient_density(potassium_per_100cal DESC);

INSERT OR REPLACE INTO mv_refresh_log
VALUES ('mv_micronutrient_density', datetime('now'), (SELECT COUNT(*) FROM mv_micronutrient_density));

-- --------------------------------------------
-- mv_nutrition_per_serving
-- Standard nutrition label per primary serving
-- --------------------------------------------
DROP TABLE IF EXISTS mv_nutrition_per_serving;

CREATE TABLE mv_nutrition_per_serving AS
SELECT * FROM vw_nutrition_per_primary_serving;

CREATE INDEX idx_mv_nserv_ndb ON mv_nutrition_per_serving(NDB_No);
CREATE INDEX idx_mv_nserv_grp ON mv_nutrition_per_serving(FdGrp_Cd);
CREATE INDEX idx_mv_nserv_cal ON mv_nutrition_per_serving(calories DESC);
CREATE INDEX idx_mv_nserv_protein ON mv_nutrition_per_serving(protein_g DESC);

INSERT OR REPLACE INTO mv_refresh_log
VALUES ('mv_nutrition_per_serving', datetime('now'), (SELECT COUNT(*) FROM mv_nutrition_per_serving));

-- --------------------------------------------
-- Summary
-- --------------------------------------------
SELECT '=== Materialized Tables Created ===' AS status;
SELECT table_name, refreshed_at, row_count FROM mv_refresh_log ORDER BY table_name;
