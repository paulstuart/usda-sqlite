# USDA SQLite Enhancement Plan: Materialized Views

## Overview

This document outlines the DDL changes to add "meta tables" (materialized views) to the USDA SQLite database. These tables provide pre-computed nutritional ratios and percentages with indexing capabilities for faster lookups.

SQLite does not support native materialized views, so we implement them as:

1. **Source Views** - Define the computation logic (the "truth")
2. **Materialized Tables** - Store computed results with indexes
3. **Refresh Mechanism** - Scripts to regenerate tables from views

---

## Naming Conventions

### Provenance Indicators

All generated/materialized tables use a `mv_` prefix to distinguish them from source data:

| Prefix | Type | Purpose |
|--------|------|---------|
| `mv_` | Materialized table | Generated from a view, can be dropped and recreated |
| `vw_` | View | Computation definition (optional, for clarity) |
| `idx_mv_` | Index | Index on materialized table |

### Naming Pattern

```text
mv_{domain}_{metric}
```

Examples:

- `mv_nutrient_pct` - Nutrient percentages per serving
- `mv_macro_ratio` - Macronutrient ratios
- `mv_protein_density` - Protein per calorie rankings

---

## Phase 1: Nutrient Percentage Tables

### 1.1 View: `vw_nutrient_per_serving`

Calculates nutrient amounts per standard serving size.

```sql
-- View definition (source of truth)
CREATE VIEW IF NOT EXISTS vw_nutrient_per_serving AS
SELECT
    n.NDB_No,
    n.Nutr_No,
    d.Tagname,
    d.NutrDesc,
    d.Units,
    n.Nutr_Val AS per_100g,
    w.Seq AS serving_seq,
    w.Amount AS serving_amount,
    w.Msre_Desc AS serving_desc,
    w.Gm_Wgt AS serving_grams,
    ROUND((n.Nutr_Val / 100.0) * w.Gm_Wgt, 2) AS per_serving,
    ROUND((n.Nutr_Val / 100.0) * w.Gm_Wgt / w.Amount, 2) AS per_unit
FROM nut_data n
JOIN nutr_def d ON d.Nutr_No = n.Nutr_No
JOIN weight w ON w.NDB_No = n.NDB_No;
```

### 1.2 Materialized Table: `mv_nutrient_per_serving`

```sql
-- Drop existing materialized table (safe refresh)
DROP TABLE IF EXISTS mv_nutrient_per_serving;

-- Create materialized table from view
CREATE TABLE mv_nutrient_per_serving AS
SELECT * FROM vw_nutrient_per_serving;

-- Add indexes for common queries
CREATE INDEX idx_mv_nps_ndb ON mv_nutrient_per_serving(NDB_No);
CREATE INDEX idx_mv_nps_nutr ON mv_nutrient_per_serving(Nutr_No);
CREATE INDEX idx_mv_nps_tagname ON mv_nutrient_per_serving(Tagname);
CREATE INDEX idx_mv_nps_per_serving ON mv_nutrient_per_serving(per_serving);
```

---

## Phase 2: Macronutrient Ratio Tables

### 2.1 View: `vw_macro_pct`

Calculates macronutrient percentages of total calories.

```sql
-- Macronutrient caloric contributions:
-- Protein: 4 kcal/g, Carbs: 4 kcal/g, Fat: 9 kcal/g

CREATE VIEW IF NOT EXISTS vw_macro_pct AS
SELECT
    f.NDB_No,
    f.Long_Desc AS name,
    f.FdGrp_Cd,
    g.FdGrp_Desc AS food_group,
    COALESCE(cal.Nutr_Val, 0) AS calories,
    COALESCE(pro.Nutr_Val, 0) AS protein_g,
    COALESCE(fat.Nutr_Val, 0) AS fat_g,
    COALESCE(carb.Nutr_Val, 0) AS carbs_g,
    -- Calories from each macro
    ROUND(COALESCE(pro.Nutr_Val, 0) * 4, 1) AS protein_cal,
    ROUND(COALESCE(fat.Nutr_Val, 0) * 9, 1) AS fat_cal,
    ROUND(COALESCE(carb.Nutr_Val, 0) * 4, 1) AS carbs_cal,
    -- Percentage of calories (guard against division by zero)
    CASE WHEN COALESCE(cal.Nutr_Val, 0) > 0
        THEN ROUND((COALESCE(pro.Nutr_Val, 0) * 4 / cal.Nutr_Val) * 100, 1)
        ELSE 0 END AS protein_pct,
    CASE WHEN COALESCE(cal.Nutr_Val, 0) > 0
        THEN ROUND((COALESCE(fat.Nutr_Val, 0) * 9 / cal.Nutr_Val) * 100, 1)
        ELSE 0 END AS fat_pct,
    CASE WHEN COALESCE(cal.Nutr_Val, 0) > 0
        THEN ROUND((COALESCE(carb.Nutr_Val, 0) * 4 / cal.Nutr_Val) * 100, 1)
        ELSE 0 END AS carbs_pct
FROM food_des f
LEFT JOIN fd_group g ON g.FdGrp_Cd = f.FdGrp_Cd
LEFT JOIN nut_data cal ON cal.NDB_No = f.NDB_No AND cal.Nutr_No = '208'  -- Energy (kcal)
LEFT JOIN nut_data pro ON pro.NDB_No = f.NDB_No AND pro.Nutr_No = '203'  -- Protein
LEFT JOIN nut_data fat ON fat.NDB_No = f.NDB_No AND fat.Nutr_No = '204'  -- Total Fat
LEFT JOIN nut_data carb ON carb.NDB_No = f.NDB_No AND carb.Nutr_No = '205'; -- Carbohydrate
```

### 2.2 Materialized Table: `mv_macro_pct`

```sql
DROP TABLE IF EXISTS mv_macro_pct;

CREATE TABLE mv_macro_pct AS
SELECT * FROM vw_macro_pct;

-- Indexes for filtering and sorting by macro percentages
CREATE INDEX idx_mv_macro_ndb ON mv_macro_pct(NDB_No);
CREATE INDEX idx_mv_macro_grp ON mv_macro_pct(FdGrp_Cd);
CREATE INDEX idx_mv_macro_protein_pct ON mv_macro_pct(protein_pct DESC);
CREATE INDEX idx_mv_macro_fat_pct ON mv_macro_pct(fat_pct DESC);
CREATE INDEX idx_mv_macro_carbs_pct ON mv_macro_pct(carbs_pct DESC);
CREATE INDEX idx_mv_macro_calories ON mv_macro_pct(calories DESC);
```

---

## Phase 3: Nutrient Density Rankings

### 3.1 View: `vw_protein_density`

Ranks foods by protein per calorie (protein density).

```sql
CREATE VIEW IF NOT EXISTS vw_protein_density AS
SELECT
    f.NDB_No,
    f.Long_Desc AS name,
    f.FdGrp_Cd,
    g.FdGrp_Desc AS food_group,
    COALESCE(cal.Nutr_Val, 0) AS calories,
    COALESCE(pro.Nutr_Val, 0) AS protein_g,
    CASE WHEN COALESCE(cal.Nutr_Val, 0) > 0
        THEN ROUND(COALESCE(pro.Nutr_Val, 0) / cal.Nutr_Val, 4)
        ELSE 0 END AS protein_per_cal,
    CASE WHEN COALESCE(cal.Nutr_Val, 0) > 0
        THEN ROUND((COALESCE(pro.Nutr_Val, 0) / cal.Nutr_Val) * 100, 2)
        ELSE 0 END AS protein_per_100cal
FROM food_des f
LEFT JOIN fd_group g ON g.FdGrp_Cd = f.FdGrp_Cd
LEFT JOIN nut_data cal ON cal.NDB_No = f.NDB_No AND cal.Nutr_No = '208'
LEFT JOIN nut_data pro ON pro.NDB_No = f.NDB_No AND pro.Nutr_No = '203'
WHERE COALESCE(cal.Nutr_Val, 0) > 0;  -- Exclude zero-calorie items
```

### 3.2 Materialized Table: `mv_protein_density`

```sql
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
```

---

## Phase 4: Micronutrient Density Tables

### 4.1 View: `vw_micronutrient_density`

Calculates key micronutrients per 100 calories.

```sql
CREATE VIEW IF NOT EXISTS vw_micronutrient_density AS
SELECT
    f.NDB_No,
    f.Long_Desc AS name,
    f.FdGrp_Cd,
    COALESCE(cal.Nutr_Val, 0) AS calories,
    -- Minerals per 100 calories
    CASE WHEN cal.Nutr_Val > 0 THEN ROUND(COALESCE(n301.Nutr_Val, 0) / cal.Nutr_Val * 100, 2) ELSE 0 END AS calcium_per_100cal,
    CASE WHEN cal.Nutr_Val > 0 THEN ROUND(COALESCE(n303.Nutr_Val, 0) / cal.Nutr_Val * 100, 2) ELSE 0 END AS iron_per_100cal,
    CASE WHEN cal.Nutr_Val > 0 THEN ROUND(COALESCE(n306.Nutr_Val, 0) / cal.Nutr_Val * 100, 2) ELSE 0 END AS potassium_per_100cal,
    CASE WHEN cal.Nutr_Val > 0 THEN ROUND(COALESCE(n307.Nutr_Val, 0) / cal.Nutr_Val * 100, 2) ELSE 0 END AS sodium_per_100cal,
    CASE WHEN cal.Nutr_Val > 0 THEN ROUND(COALESCE(n309.Nutr_Val, 0) / cal.Nutr_Val * 100, 2) ELSE 0 END AS zinc_per_100cal,
    -- Vitamins per 100 calories
    CASE WHEN cal.Nutr_Val > 0 THEN ROUND(COALESCE(n401.Nutr_Val, 0) / cal.Nutr_Val * 100, 2) ELSE 0 END AS vitC_per_100cal,
    CASE WHEN cal.Nutr_Val > 0 THEN ROUND(COALESCE(n418.Nutr_Val, 0) / cal.Nutr_Val * 100, 4) ELSE 0 END AS vitB12_per_100cal,
    CASE WHEN cal.Nutr_Val > 0 THEN ROUND(COALESCE(n430.Nutr_Val, 0) / cal.Nutr_Val * 100, 2) ELSE 0 END AS vitK_per_100cal
FROM food_des f
LEFT JOIN nut_data cal ON cal.NDB_No = f.NDB_No AND cal.Nutr_No = '208'
LEFT JOIN nut_data n301 ON n301.NDB_No = f.NDB_No AND n301.Nutr_No = '301'  -- Calcium
LEFT JOIN nut_data n303 ON n303.NDB_No = f.NDB_No AND n303.Nutr_No = '303'  -- Iron
LEFT JOIN nut_data n306 ON n306.NDB_No = f.NDB_No AND n306.Nutr_No = '306'  -- Potassium
LEFT JOIN nut_data n307 ON n307.NDB_No = f.NDB_No AND n307.Nutr_No = '307'  -- Sodium
LEFT JOIN nut_data n309 ON n309.NDB_No = f.NDB_No AND n309.Nutr_No = '309'  -- Zinc
LEFT JOIN nut_data n401 ON n401.NDB_No = f.NDB_No AND n401.Nutr_No = '401'  -- Vitamin C
LEFT JOIN nut_data n418 ON n418.NDB_No = f.NDB_No AND n418.Nutr_No = '418'  -- Vitamin B-12
LEFT JOIN nut_data n430 ON n430.NDB_No = f.NDB_No AND n430.Nutr_No = '430'  -- Vitamin K
WHERE COALESCE(cal.Nutr_Val, 0) > 0;
```

### 4.2 Materialized Table: `mv_micronutrient_density`

```sql
DROP TABLE IF EXISTS mv_micronutrient_density;

CREATE TABLE mv_micronutrient_density AS
SELECT * FROM vw_micronutrient_density;

CREATE INDEX idx_mv_micro_ndb ON mv_micronutrient_density(NDB_No);
CREATE INDEX idx_mv_micro_grp ON mv_micronutrient_density(FdGrp_Cd);
CREATE INDEX idx_mv_micro_calcium ON mv_micronutrient_density(calcium_per_100cal DESC);
CREATE INDEX idx_mv_micro_iron ON mv_micronutrient_density(iron_per_100cal DESC);
CREATE INDEX idx_mv_micro_potassium ON mv_micronutrient_density(potassium_per_100cal DESC);
```

---

## Phase 5: Serving Size Normalized Table

### 5.1 View: `vw_primary_serving`

Selects the "default" serving (Seq=1) for each food item.

```sql
CREATE VIEW IF NOT EXISTS vw_primary_serving AS
SELECT
    f.NDB_No,
    f.Long_Desc AS name,
    f.FdGrp_Cd,
    w.Msre_Desc AS serving,
    w.Gm_Wgt AS serving_grams,
    w.Amount AS serving_units
FROM food_des f
JOIN weight w ON w.NDB_No = f.NDB_No AND w.Seq = '1';
```

### 5.2 View: `vw_nutrition_per_primary_serving`

Full nutrition facts per primary serving.

```sql
CREATE VIEW IF NOT EXISTS vw_nutrition_per_primary_serving AS
SELECT
    s.NDB_No,
    s.name,
    s.FdGrp_Cd,
    s.serving,
    s.serving_grams,
    ROUND((cal.Nutr_Val / 100.0) * s.serving_grams, 0) AS calories,
    ROUND((pro.Nutr_Val / 100.0) * s.serving_grams, 1) AS protein_g,
    ROUND((fat.Nutr_Val / 100.0) * s.serving_grams, 1) AS fat_g,
    ROUND((carb.Nutr_Val / 100.0) * s.serving_grams, 1) AS carbs_g,
    ROUND((fib.Nutr_Val / 100.0) * s.serving_grams, 1) AS fiber_g,
    ROUND((sug.Nutr_Val / 100.0) * s.serving_grams, 1) AS sugar_g,
    ROUND((sod.Nutr_Val / 100.0) * s.serving_grams, 0) AS sodium_mg
FROM vw_primary_serving s
LEFT JOIN nut_data cal ON cal.NDB_No = s.NDB_No AND cal.Nutr_No = '208'
LEFT JOIN nut_data pro ON pro.NDB_No = s.NDB_No AND pro.Nutr_No = '203'
LEFT JOIN nut_data fat ON fat.NDB_No = s.NDB_No AND fat.Nutr_No = '204'
LEFT JOIN nut_data carb ON carb.NDB_No = s.NDB_No AND carb.Nutr_No = '205'
LEFT JOIN nut_data fib ON fib.NDB_No = s.NDB_No AND fib.Nutr_No = '291'   -- Dietary fiber
LEFT JOIN nut_data sug ON sug.NDB_No = s.NDB_No AND sug.Nutr_No = '269'   -- Total sugars
LEFT JOIN nut_data sod ON sod.NDB_No = s.NDB_No AND sod.Nutr_No = '307';  -- Sodium
```

### 5.3 Materialized Table: `mv_nutrition_per_serving`

```sql
DROP TABLE IF EXISTS mv_nutrition_per_serving;

CREATE TABLE mv_nutrition_per_serving AS
SELECT * FROM vw_nutrition_per_primary_serving;

CREATE INDEX idx_mv_nserv_ndb ON mv_nutrition_per_serving(NDB_No);
CREATE INDEX idx_mv_nserv_grp ON mv_nutrition_per_serving(FdGrp_Cd);
CREATE INDEX idx_mv_nserv_cal ON mv_nutrition_per_serving(calories DESC);
CREATE INDEX idx_mv_nserv_protein ON mv_nutrition_per_serving(protein_g DESC);
```

---

## Refresh Mechanism

### refresh_mv.sql

Script to regenerate all materialized tables:

```sql
-- ============================================
-- MATERIALIZED VIEW REFRESH SCRIPT
-- Run this after any source data changes
-- ============================================

-- Record refresh timestamp
CREATE TABLE IF NOT EXISTS mv_refresh_log (
    table_name TEXT PRIMARY KEY,
    refreshed_at TEXT,
    row_count INTEGER
);

-- Refresh mv_nutrient_per_serving
DROP TABLE IF EXISTS mv_nutrient_per_serving;
CREATE TABLE mv_nutrient_per_serving AS SELECT * FROM vw_nutrient_per_serving;
CREATE INDEX idx_mv_nps_ndb ON mv_nutrient_per_serving(NDB_No);
CREATE INDEX idx_mv_nps_nutr ON mv_nutrient_per_serving(Nutr_No);
CREATE INDEX idx_mv_nps_tagname ON mv_nutrient_per_serving(Tagname);
CREATE INDEX idx_mv_nps_per_serving ON mv_nutrient_per_serving(per_serving);
INSERT OR REPLACE INTO mv_refresh_log VALUES ('mv_nutrient_per_serving', datetime('now'), (SELECT COUNT(*) FROM mv_nutrient_per_serving));

-- Refresh mv_macro_pct
DROP TABLE IF EXISTS mv_macro_pct;
CREATE TABLE mv_macro_pct AS SELECT * FROM vw_macro_pct;
CREATE INDEX idx_mv_macro_ndb ON mv_macro_pct(NDB_No);
CREATE INDEX idx_mv_macro_grp ON mv_macro_pct(FdGrp_Cd);
CREATE INDEX idx_mv_macro_protein_pct ON mv_macro_pct(protein_pct DESC);
CREATE INDEX idx_mv_macro_fat_pct ON mv_macro_pct(fat_pct DESC);
CREATE INDEX idx_mv_macro_carbs_pct ON mv_macro_pct(carbs_pct DESC);
CREATE INDEX idx_mv_macro_calories ON mv_macro_pct(calories DESC);
INSERT OR REPLACE INTO mv_refresh_log VALUES ('mv_macro_pct', datetime('now'), (SELECT COUNT(*) FROM mv_macro_pct));

-- Refresh mv_protein_density
DROP TABLE IF EXISTS mv_protein_density;
CREATE TABLE mv_protein_density AS
SELECT *,
    RANK() OVER (ORDER BY protein_per_cal DESC) AS overall_rank,
    RANK() OVER (PARTITION BY FdGrp_Cd ORDER BY protein_per_cal DESC) AS group_rank
FROM vw_protein_density;
CREATE INDEX idx_mv_pd_ndb ON mv_protein_density(NDB_No);
CREATE INDEX idx_mv_pd_density ON mv_protein_density(protein_per_cal DESC);
CREATE INDEX idx_mv_pd_overall_rank ON mv_protein_density(overall_rank);
CREATE INDEX idx_mv_pd_grp_rank ON mv_protein_density(FdGrp_Cd, group_rank);
INSERT OR REPLACE INTO mv_refresh_log VALUES ('mv_protein_density', datetime('now'), (SELECT COUNT(*) FROM mv_protein_density));

-- Refresh mv_micronutrient_density
DROP TABLE IF EXISTS mv_micronutrient_density;
CREATE TABLE mv_micronutrient_density AS SELECT * FROM vw_micronutrient_density;
CREATE INDEX idx_mv_micro_ndb ON mv_micronutrient_density(NDB_No);
CREATE INDEX idx_mv_micro_grp ON mv_micronutrient_density(FdGrp_Cd);
CREATE INDEX idx_mv_micro_calcium ON mv_micronutrient_density(calcium_per_100cal DESC);
CREATE INDEX idx_mv_micro_iron ON mv_micronutrient_density(iron_per_100cal DESC);
CREATE INDEX idx_mv_micro_potassium ON mv_micronutrient_density(potassium_per_100cal DESC);
INSERT OR REPLACE INTO mv_refresh_log VALUES ('mv_micronutrient_density', datetime('now'), (SELECT COUNT(*) FROM mv_micronutrient_density));

-- Refresh mv_nutrition_per_serving
DROP TABLE IF EXISTS mv_nutrition_per_serving;
CREATE TABLE mv_nutrition_per_serving AS SELECT * FROM vw_nutrition_per_primary_serving;
CREATE INDEX idx_mv_nserv_ndb ON mv_nutrition_per_serving(NDB_No);
CREATE INDEX idx_mv_nserv_grp ON mv_nutrition_per_serving(FdGrp_Cd);
CREATE INDEX idx_mv_nserv_cal ON mv_nutrition_per_serving(calories DESC);
CREATE INDEX idx_mv_nserv_protein ON mv_nutrition_per_serving(protein_g DESC);
INSERT OR REPLACE INTO mv_refresh_log VALUES ('mv_nutrition_per_serving', datetime('now'), (SELECT COUNT(*) FROM mv_nutrition_per_serving));

-- Show refresh summary
SELECT * FROM mv_refresh_log ORDER BY table_name;
```

---

## Data Management Commands

### List all materialized tables

```sql
SELECT name FROM sqlite_master
WHERE type = 'table' AND name LIKE 'mv_%'
ORDER BY name;
```

### Drop all materialized tables (safe cleanup)

```sql
-- Views remain intact; tables can be regenerated
DROP TABLE IF EXISTS mv_nutrient_per_serving;
DROP TABLE IF EXISTS mv_macro_pct;
DROP TABLE IF EXISTS mv_protein_density;
DROP TABLE IF EXISTS mv_micronutrient_density;
DROP TABLE IF EXISTS mv_nutrition_per_serving;
DROP TABLE IF EXISTS mv_refresh_log;
```

### Check materialized table freshness

```sql
SELECT
    table_name,
    refreshed_at,
    row_count,
    ROUND(julianday('now') - julianday(refreshed_at), 2) AS days_old
FROM mv_refresh_log
ORDER BY refreshed_at DESC;
```

---

## Example Queries Using Materialized Tables

### Top 20 highest protein density foods

```sql
SELECT overall_rank, name, food_group, protein_per_100cal, calories
FROM mv_protein_density
WHERE calories >= 50  -- Exclude very low calorie items
ORDER BY overall_rank
LIMIT 20;
```

### Foods with >40% calories from protein

```sql
SELECT name, food_group, protein_pct, fat_pct, carbs_pct, calories
FROM mv_macro_pct
WHERE protein_pct > 40
ORDER BY protein_pct DESC;
```

### Calcium-dense foods (per 100 calories)

```sql
SELECT name, FdGrp_Cd, calcium_per_100cal, calories
FROM mv_micronutrient_density
WHERE calcium_per_100cal > 50
ORDER BY calcium_per_100cal DESC
LIMIT 20;
```

### Nutrition facts per serving for a search term

```sql
SELECT name, serving, serving_grams, calories, protein_g, fat_g, carbs_g
FROM mv_nutrition_per_serving
WHERE name LIKE '%chicken%breast%'
ORDER BY calories;
```

---

## Implementation Order

1. **Create base views** (`vw_*`) - these define the computation logic
2. **Create refresh log table** - tracks materialization timestamps
3. **Run initial materialization** - populate `mv_*` tables
4. **Add to build process** - integrate `refresh_mv.sql` into data loading pipeline

---

## File Organization

```text
usda-sqlite/
├── schema.sql           # Core table definitions
├── views.sql            # Existing views (keep as-is)
├── mv_views.sql         # NEW: Materialized view source definitions (vw_*)
├── mv_tables.sql        # NEW: Initial materialized table creation
├── refresh_mv.sql       # NEW: Refresh script for all mv_* tables
├── load.sql             # Data import (add refresh_mv.sql call at end)
└── ENHANCEMENTS.md      # This document
```

---

## Notes on Provenance

1. **Prefix convention**: All `mv_*` tables are derived/generated and can be safely dropped
2. **Source views**: The `vw_*` views are the source of truth for all calculations
3. **Refresh log**: `mv_refresh_log` tracks when each table was last regenerated
4. **No foreign keys**: Materialized tables intentionally omit FK constraints for faster refresh
5. **Idempotent refresh**: The refresh script can be run multiple times safely (DROP IF EXISTS)

This design ensures that any materialized table can be regenerated at any time from the underlying views, maintaining clear data lineage and simplifying maintenance.
