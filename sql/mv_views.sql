-- ============================================
-- MATERIALIZED VIEW SOURCE DEFINITIONS
-- These views define the computation logic
-- for all mv_* materialized tables
-- ============================================

-- --------------------------------------------
-- vw_nutrient_per_serving
-- Calculates nutrient amounts per serving size
-- --------------------------------------------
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

-- --------------------------------------------
-- vw_macro_pct
-- Macronutrient percentages of total calories
-- Protein: 4 kcal/g, Carbs: 4 kcal/g, Fat: 9 kcal/g
-- --------------------------------------------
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

-- --------------------------------------------
-- vw_protein_density
-- Ranks foods by protein per calorie
-- --------------------------------------------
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

-- --------------------------------------------
-- vw_micronutrient_density
-- Key micronutrients per 100 calories
-- --------------------------------------------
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

-- --------------------------------------------
-- vw_primary_serving
-- Default serving (Seq=1) for each food
-- --------------------------------------------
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

-- --------------------------------------------
-- vw_nutrition_per_primary_serving
-- Full nutrition facts per primary serving
-- --------------------------------------------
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
