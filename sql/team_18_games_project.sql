-- PART 1: Clean Up Any Existing Tables 

DROP TABLE IF EXISTS game_platforms CASCADE;
DROP TABLE IF EXISTS games CASCADE;
DROP TABLE IF EXISTS platforms CASCADE;
DROP TABLE IF EXISTS companies CASCADE;
DROP TABLE IF EXISTS genres CASCADE;

-- Temporary staging tables (explained in Part 2):
DROP TABLE IF EXISTS game_dataset_staging CASCADE;
DROP TABLE IF EXISTS remaining_columns_staging CASCADE;

-- PART 2: Staging Tables -- Importing the Raw CSV Files

-- The final tables are split up, but our source data is two CSV files:
-- 1. game_dataset.csv        = 1,000 games, 14 columns (genre, rating, platforms, etc)
-- 2. Remaining_Columns.csv   = developer and publisher for 109 of those games (specifically action games)
-- Copy can only load a file into a table whose columns match the file, so we did it in two steps
--   The first step was to load each CSV  into a staging table that mirrors the file (this part)
--   The secopy the data from the staging tables into the final tables with INSERT INTO ... SELECT (Part 5)
-- Once the final tables are filled, we dropped the staging tables (Part 9).

-- Staging table 1: mirrors game_dataset.csv
CREATE TABLE game_dataset_staging (
    name            varchar(100),
    primary_genre   varchar(30),
    rating          numeric(3,2),
    ratings_count   integer,
    release_year    smallint,
    metacritic      numeric(4,1),
    playtime        integer,
    genre_count     smallint,
    game_type       varchar(20),
    platform_count  smallint,
    pc              boolean,
    console         boolean,
    mobile          boolean,
    esrb_rating     varchar(20)
);

COPY game_dataset_staging
  FROM '/Users/risha/OneDrive/Documents/INST123/Project/game_dataset.csv'
  WITH (FORMAT CSV, HEADER);

-- Staging table 2: mirrors Remaining_Columns.csv 
CREATE TABLE remaining_columns_staging (
    game_name   varchar(100),
    developer   varchar(100),
    publisher   varchar(100)
);

COPY remaining_columns_staging
  FROM '/Users/risha/OneDrive/Documents/INST123/Project/Remaining Columns.csv'
  WITH (FORMAT CSV, HEADER);


-- PART 3: Inspecting and Cleaning the Staged Data 
-- Before building the final tables we checked the raw data for problems

-- Did both files import completely? (Expected: 1000 games and 109 developer/publisher rows)
SELECT count(*) AS games_rows FROM game_dataset_staging;
SELECT count(*) AS company_rows FROM remaining_columns_staging;

-- Duplicate game names? (Expected: no rows come back)
SELECT name, release_year, count(*) AS name_count
FROM game_dataset_staging
GROUP BY name, release_year
HAVING count(*) > 1;

-- Check the values inside a category column 
SELECT game_type, count(*) AS type_count
FROM game_dataset_staging
GROUP BY game_type
ORDER BY game_type;

-- Problem: 63 games have the text 'None' in game_type. It's a real piece of text, so count() 
-- would treat it as data and our check constraint in Part 4 would reject it.
-- A real missing value is null. Fix it with update.
UPDATE game_dataset_staging
SET game_type = NULL
WHERE game_type = 'None';

-- Verify above step:
SELECT game_type, count(*) AS type_count
FROM game_dataset_staging
GROUP BY game_type
ORDER BY game_type;

-- Missing values: count(*) counts every row, count(column) counts only the non-null values.
-- The gap between the two numbers is the number of missing values in that column.
SELECT count(*) AS total_rows,
       count(primary_genre) AS has_genre,
       count(metacritic) AS has_metacritic,
       count(game_type) AS has_game_type,
       count(esrb_rating) AS has_esrb_rating
FROM game_dataset_staging;

-- The two games with a missing genre (we keep them and leave their genre empty/null):
SELECT name, primary_genre, release_year
FROM game_dataset_staging
WHERE primary_genre IS NULL;

-- Valid ranges? (Expected: 0-5 rating and years between 2015-2025) 
SELECT min(rating) AS min_rating, max(rating) AS max_rating,
       min(release_year) AS first_year, max(release_year) AS last_year,
       min(metacritic) AS min_metacritic, max(metacritic) AS max_metacritic
FROM game_dataset_staging;

-- Playtime is stored in hours and many games show 0. This is likely due to taking the floor.
-- So 0 means "under 1 hour or unknown").
-- We keep the 0s but we will exclude them when we calculate average playtimes.
SELECT count(*) AS games_with_zero_playtime
FROM game_dataset_staging
WHERE playtime = 0;

-- Do all 109 game names in the developer file match a game in the main file? (Expected: 0 unmatched)
SELECT count(*) AS unmatched_names
FROM remaining_columns_staging AS r
WHERE NOT EXISTS (SELECT name
                  FROM game_dataset_staging
                  WHERE name = r.game_name);

-- Inconsistent company names. Look through this list for typos and spacing problems:
SELECT developer, count(*) AS developer_count
FROM remaining_columns_staging
GROUP BY developer
ORDER BY developer ASC;

-- The same check for the publisher column:
SELECT publisher, count(*) AS publisher_count
FROM remaining_columns_staging
GROUP BY publisher
ORDER BY publisher ASC;

-- Problem: some names have an extra space on the end ('Paradox ' and 'Saber Interactive '). They look normal on
-- screen, but the database would treat 'Paradox' and 'Paradox ' as two different companies. 
-- Length() reveals the hidden space:
SELECT game_name, developer, length(developer) AS developer_length,
       publisher, length(publisher) AS publisher_length
FROM remaining_columns_staging
WHERE developer LIKE 'Paradox%' OR developer LIKE 'Saber Interactive%'
   OR publisher LIKE 'Paradox%' OR publisher LIKE 'Saber Interactive%';

-- Fix them in both columns (developer and publisher), using like to catch every variation:
UPDATE remaining_columns_staging
SET developer = 'Paradox'
WHERE developer LIKE 'Paradox%';

UPDATE remaining_columns_staging
SET publisher = 'Paradox'
WHERE publisher LIKE 'Paradox%';

UPDATE remaining_columns_staging
SET developer = 'Saber Interactive'
WHERE developer LIKE 'Saber Interactive%';

UPDATE remaining_columns_staging
SET publisher = 'Saber Interactive'
WHERE publisher LIKE 'Saber Interactive%';

-- Verify the fix (the name lengths should now be 7 for Paradox and 17 for Saber Interactive, with no trailing space):
SELECT game_name, developer, length(developer) AS developer_length,
       publisher, length(publisher) AS publisher_length
FROM remaining_columns_staging
WHERE developer LIKE 'Paradox%' OR developer LIKE 'Saber Interactive%'
   OR publisher LIKE 'Paradox%' OR publisher LIKE 'Saber Interactive%';

-- Note: a few names look similar (like 'Deck13' and 'Deck13 Interactive', or 'Sony' and 'Sony Interactive
-- Entertainment'). We left these alone because they may be different companies or different names for the same
-- company over time, and we do not want to guess about real-world facts.



-- PART 4: Creating the Final Tables 
--   Note: a game can be on many platforms and a platform has many games, so they are linked by a table of pairs

-- genres: one row per genre
CREATE TABLE genres (
    genre_id bigserial,                                -- Auto-numbered unique ID (surrogate key)
    genre_name varchar(30) NOT NULL,                   -- e.g., 'Action'. Required.
    CONSTRAINT genre_key PRIMARY KEY (genre_id),
    CONSTRAINT genre_name_unique UNIQUE (genre_name)   -- The same genre cannot be entered twice
);

-- companies: one row per developer or publisher. A single company can be a developer on one game and the
-- publisher on another (or both on the same game), so one table is used for both roles.
CREATE TABLE companies (
    company_id bigserial,
    company_name varchar(100) NOT NULL,
    CONSTRAINT company_key PRIMARY KEY (company_id),
    CONSTRAINT company_name_unique UNIQUE (company_name)
);

-- platforms: one row per platform. To track a new platform (like VR), just insert a new row here.
CREATE TABLE platforms (
    platform_id bigserial,
    platform_name varchar(30) NOT NULL,
    CONSTRAINT platform_key PRIMARY KEY (platform_id),
    CONSTRAINT platform_name_unique UNIQUE (platform_name)
);

-- games: the main table. One row per game.
CREATE TABLE games (
    game_id bigserial,                                         -- Auto-numbered unique ID replaces name as the key
    name varchar(100) NOT NULL,                                -- Game title. Required.
    genre_id integer REFERENCES genres (genre_id),             -- FOREIGN KEY -> genres (may be null if genre unknown)
    developer_id integer REFERENCES companies (company_id),    -- FOREIGN KEY -> companies (null if developer unknown)
    publisher_id integer REFERENCES companies (company_id),    -- FOREIGN KEY -> companies (null if publisher unknown)
    release_year smallint NOT NULL,                            -- Required
    rating numeric(3,2) NOT NULL,                              -- Average user rating (0 to 5). Required.
    ratings_count integer NOT NULL,                            -- How many users rated the game. Required.
    metacritic smallint,                                       -- Critic score (0 to 100). Many games have none, so null is allowed.
    playtime_hours integer NOT NULL,                           -- Average playtime in hours (was called playtime)
    game_type varchar(20),                                     -- Singleplayer, Multiplayer, or Both (null = unknown)
    esrb_rating varchar(20),                                   -- Age rating (null = not rated in the source data)
    CONSTRAINT game_key PRIMARY KEY (game_id),
    CONSTRAINT game_name_year_unique UNIQUE (name, release_year),  -- Replaces "name as primary key": a title can
                                                                   -- repeat only if the release year differs
    CONSTRAINT check_release_year CHECK (release_year BETWEEN 2000 AND 2025),  -- The proposal's date range
    CONSTRAINT check_rating CHECK (rating BETWEEN 0 AND 5),
    CONSTRAINT check_ratings_count CHECK (ratings_count >= 0),
    CONSTRAINT check_metacritic CHECK (metacritic BETWEEN 0 AND 100),
    CONSTRAINT check_playtime CHECK (playtime_hours >= 0),
    CONSTRAINT check_game_type CHECK (game_type IN ('Singleplayer', 'Multiplayer', 'Both')),
    CONSTRAINT check_esrb_rating CHECK (esrb_rating IN ('Everyone', 'Everyone 10+', 'Teen', 'Mature',
                                                         'Adults Only', 'Rating Pending'))
);

-- game_platforms: the link table. Each row says "this game is available on this platform".
-- The composite primary key means the same game + platform pair cannot appear twice.
-- genre_count and platform_count are no longer stored: count the rows here instead.
CREATE TABLE game_platforms (
    game_id integer REFERENCES games (game_id),
    platform_id integer REFERENCES platforms (platform_id),
    CONSTRAINT game_platform_key PRIMARY KEY (game_id, platform_id)
);


-- PART 5: Filling the Final Tables

-- 5a. genres: one row for each different genre in the data.
-- length(primary_genre) > 0 filters out the 2 games with a null genre (length of null is null, which is never > 0).
-- DISTINCT gives each genre once
INSERT INTO genres (genre_name)
  SELECT DISTINCT primary_genre
    FROM game_dataset_staging
    WHERE length(primary_genre) > 0
    ORDER BY primary_genre;

-- 5b. companies, step 1: every developer (DISTINCT, so each company is added once).
INSERT INTO companies (company_name)
  SELECT DISTINCT developer
    FROM remaining_columns_staging
    ORDER BY developer;

-- 5b. companies, step 2: add publishers that are NOT already in the table (for example Ubisoft is both).
INSERT INTO companies (company_name)
  SELECT DISTINCT publisher
    FROM remaining_columns_staging AS r
    WHERE NOT EXISTS (SELECT company_name
                      FROM companies
                      WHERE company_name = r.publisher)
    ORDER BY publisher;

-- 5c. platforms: only three values, so we type them directly
INSERT INTO platforms (platform_name)
  VALUES ('PC'),
         ('Console'),
         ('Mobile');

-- 5d. games: Each LEFT JOIN swaps a piece of text for an ID number:
--   genres      : the genre name -> genre_id
--   remaining_columns_staging : finds this game's developer/publisher text (if it has any)
--   companies d : developer text -> developer_id
--   companies p : publisher text -> publisher_id (companies is joined TWICE, with two different aliases)
-- LEFT JOIN keeps all 1,000 games, including the 891 with no developer data (they get nulls).
-- CAST turns the staging metacritic (numeric) into a whole number.
-- ORDER BY means game_id 1 is the highest-rated game.
INSERT INTO games (name, genre_id, developer_id, publisher_id, release_year, rating, ratings_count,
                   metacritic, playtime_hours, game_type, esrb_rating)
  SELECT s.name,
         g.genre_id,
         d.company_id,
         p.company_id,
         s.release_year,
         s.rating,
         s.ratings_count,
         CAST(s.metacritic AS smallint),
         s.playtime,
         s.game_type,
         s.esrb_rating
    FROM game_dataset_staging AS s LEFT JOIN genres AS g
      ON s.primary_genre = g.genre_name
    LEFT JOIN remaining_columns_staging AS r
      ON s.name = r.game_name
    LEFT JOIN companies AS d
      ON r.developer = d.company_name
    LEFT JOIN companies AS p
      ON r.publisher = p.company_name
    ORDER BY s.rating DESC, s.name ASC;

-- 5e. game_platforms: turn the old true/false columns (pc, console, mobile) into one row per game + platform.
-- Each game is matched to the games table using name AND release_year (the pair we made UNIQUE), and then to the
-- platforms table. The or conditions say: "match PC if pc is true, match Console if console is true, ...".
-- A game that is on 2 platforms creates 2 rows; a game on 3 platforms creates 3 rows.
INSERT INTO game_platforms (game_id, platform_id)
  SELECT g.game_id, p.platform_id
    FROM game_dataset_staging AS s JOIN games AS g
      ON s.name = g.name
         AND s.release_year = g.release_year
    JOIN platforms AS p
      ON (s.pc = true AND p.platform_name = 'PC')
         OR (s.console = true AND p.platform_name = 'Console')
         OR (s.mobile = true AND p.platform_name = 'Mobile');


-- PART 6: Verifying the Load 
-- (Expected: 1000 games, 18 genres, 109 companies (80 developers + 29 publisher-only companies), 3 platforms, and the
-- same number of game_platforms rows as there are "true" values in the staging pc/console/mobile columns.)
SELECT
    (SELECT count(*) FROM game_dataset_staging) AS staging_games,
    (SELECT count(*) FROM games) AS games,
    (SELECT count(*) FROM genres) AS genres,
    (SELECT count(*) FROM companies) AS companies,
    (SELECT count(*) FROM platforms) AS platforms,
    (SELECT count(*) FROM game_platforms) AS game_platforms;

-- Did every platform "true" turn into a row? Add up the true values in the staging table 
-- and compare to the number of rows in game_platforms. The two numbers must match.
SELECT
    (SELECT sum(CASE WHEN pc = true THEN 1 ELSE 0 END)
            + sum(CASE WHEN console = true THEN 1 ELSE 0 END)
            + sum(CASE WHEN mobile = true THEN 1 ELSE 0 END)
       FROM game_dataset_staging) AS platform_flags_in_staging,
    (SELECT count(*) FROM game_platforms) AS rows_in_game_platforms;

-- Did the foreign keys connect? Games with a developer and publisher should be 109 (all the rows from the second file).
SELECT count(developer_id) AS games_with_developer,
       count(publisher_id) AS games_with_publisher,
       count(genre_id) AS games_with_genre
FROM games;

-- A peek at the finished tables:
SELECT * FROM genres ORDER BY genre_id;
SELECT * FROM platforms ORDER BY platform_id;
SELECT * FROM companies ORDER BY company_id LIMIT 10;
SELECT * FROM games ORDER BY game_id LIMIT 10;
SELECT * FROM game_platforms ORDER BY game_id, platform_id LIMIT 10;


-- Verifying the 15 row minimum requirement
SELECT count(*) AS total_rows
  FROM genres;

SELECT count(*) AS total_rows
  FROM platforms;

SELECT count(*) AS total_rows
  FROM companies;

SELECT count(*) AS total_rows
  FROM games;

SELECT count(*) AS total_rows
  FROM game_platforms;


-- Constraints are doing their job. Each of these inserts is supposed to fail. They are commented out
-- so the file keeps running;
--
-- INSERT INTO games (name, release_year, rating, ratings_count, playtime_hours)     -- fails: duplicate name + year
--   VALUES ('Bloodborne', 2015, 4.0, 10, 5);
-- INSERT INTO games (name, release_year, rating, ratings_count, playtime_hours)     -- fails: rating above 5
--   VALUES ('Test Game', 2020, 7.5, 10, 5);
-- INSERT INTO games (name, genre_id, release_year, rating, ratings_count, playtime_hours)  -- fails: no genre_id 999
--   VALUES ('Test Game', 999, 2020, 4.0, 10, 5);


-- PART 7: Speeding Up Queries with Indices:

CREATE INDEX games_genre_idx ON games (genre_id);
CREATE INDEX games_developer_idx ON games (developer_id);
CREATE INDEX games_publisher_idx ON games (publisher_id);
CREATE INDEX game_platforms_platform_idx ON game_platforms (platform_id);



-- PART 8: Views and a Function 
-- Instead of a duplicate action_games table, we save the query that finds
-- action games. It always shows current data, so there is nothing to keep in sync.

-- First, a view that joins everything about a game into one easy-to-read result.
-- Left joins keep every game even the ones with no genre or developer data.
CREATE OR REPLACE VIEW game_details AS
  SELECT g.game_id,
         g.name,
         ge.genre_name,
         d.company_name AS developer,
         p.company_name AS publisher,
         g.release_year,
         g.rating,
         g.ratings_count,
         g.metacritic,
         g.playtime_hours,
         g.game_type,
         g.esrb_rating
    FROM games AS g LEFT JOIN genres AS ge
      ON g.genre_id = ge.genre_id
    LEFT JOIN companies AS d
      ON g.developer_id = d.company_id
    LEFT JOIN companies AS p
      ON g.publisher_id = p.company_id
    ORDER BY g.game_id;

-- Next action_games is now just a view built on top of game_details. 
CREATE OR REPLACE VIEW action_games AS
  SELECT game_id, name, developer, publisher, release_year, rating, ratings_count,
         metacritic, game_type, esrb_rating
    FROM game_details
    WHERE genre_name = 'Action'
      AND release_year BETWEEN 2000 AND 2025;

-- Query the views just like tables:
SELECT name, developer, publisher, release_year, rating
  FROM action_games
  ORDER BY rating DESC
  LIMIT 5;

--Percent Change Function
CREATE OR REPLACE FUNCTION percent_change(new_value numeric, old_value numeric,
      decimal_places integer DEFAULT 1)
  RETURNS numeric AS
    'SELECT round(((new_value - old_value) / old_value) * 100, decimal_places);'
  LANGUAGE SQL
  IMMUTABLE
  RETURNS NULL ON NULL INPUT;

-- Test (Expected: 1.85)
SELECT percent_change(110, 108, 2);


-- PART 9: Removing the Staging Tables
-- The staging tables were only a loading dock. Everything now lives in the five final tables, so we remove them

DROP TABLE game_dataset_staging CASCADE;
DROP TABLE remaining_columns_staging CASCADE;

-- Verify: only the five project tables should be listed:
SELECT table_name
FROM information_schema.tables
WHERE table_name IN ('genres', 'companies', 'platforms', 'games', 'game_platforms',
                     'game_dataset_staging', 'remaining_columns_staging')
ORDER BY table_name;

--Query 1:
-- Requirements: A (3 tables), B (WHERE)
-- Answers the proposal question: "Which action video games have the highest user reviews?"
-- Games with very few ratings can have a high average by luck, so we require at least 1,000 user ratings.
-- Two joins to companies (aliased d and p) retrieve the developer and the publisher separately.
-- Highest-Rated Core Action Games With 1,000+ User Ratings, Including Developer and Publisher
SELECT g.name,
       d.company_name AS developer,
       p.company_name AS publisher,
       g.release_year,
       g.rating,
       g.ratings_count
FROM games AS g JOIN genres AS ge
  ON g.genre_id = ge.genre_id
LEFT JOIN companies AS d
  ON g.developer_id = d.company_id
LEFT JOIN companies AS p
  ON g.publisher_id = p.company_id
WHERE ge.genre_name = 'Action'
  AND g.ratings_count >= 1000
ORDER BY g.rating DESC, g.ratings_count DESC
LIMIT 10;

-- Query 2:
-- Requirements: A (2 tables + CTE), B (HAVING), C (COUNT, AVG, dense_rank)
-- Answers: "Which developer company has the most action video games?"
-- Only core Action games have developer data. The CTE does the counting, then dense_rank() numbers the developers
-- with no gaps for ties.
-- Developers Ranked by Number of Core Action Games, With Their Average Ratings
WITH developer_totals (developer, num_games, avg_rating, avg_metacritic) AS
    (SELECT c.company_name,
            count(g.game_id),
            round(avg(g.rating), 2),
            round(avg(g.metacritic), 1)
     FROM games AS g JOIN companies AS c
       ON g.developer_id = c.company_id
     GROUP BY c.company_name
     HAVING count(g.game_id) >= 2)
SELECT dense_rank() OVER (ORDER BY num_games DESC) AS developer_rank,
       developer,
       num_games,
       avg_rating,
       avg_metacritic
FROM developer_totals
ORDER BY developer_rank, avg_rating DESC;


-- Query 3:
-- Requirements: A (3 tables), B (WHERE + HAVING), C (COUNT, SUM, COUNT DISTINCT, CASE inside SUM)
-- Answers: "Which publishers have published the most action video games from 2000-2025?"
-- The CASE counts how many of a publisher's games were also developed by that same company (self-published).
-- Publishers by Number of Core Action Games, Their Reach in User Ratings, and How Many They Developed Themselves
SELECT p.company_name AS publisher,
       count(g.game_id) AS num_games,
       count(DISTINCT g.developer_id) AS different_developers,
       sum(CASE WHEN g.developer_id = g.publisher_id THEN 1 ELSE 0 END) AS self_developed,
       sum(g.ratings_count) AS total_user_ratings
FROM games AS g JOIN companies AS p
  ON g.publisher_id = p.company_id
JOIN genres AS ge
  ON g.genre_id = ge.genre_id
WHERE ge.genre_name = 'Action'
  AND g.release_year BETWEEN 2000 AND 2025
GROUP BY p.company_name
HAVING count(g.game_id) >= 3
ORDER BY num_games DESC, total_user_ratings DESC;


-- Query 4
-- Requirements: A (2 tables, CTE joined to itself), B (WHERE), C (COUNT, GROUP BY, user-defined function)
-- Answers: "How many action games were released per year from 2000-2025?" and adds year-over-year change.
-- A CTE counts games per year. The CTE is joined to itself so each year lines up with the previous year
-- (cur.release_year = prev.release_year + 1), then the percent_change() function from Part 8 calculates the change.
-- A year only appears if the PREVIOUS year also has games. The data has none in 2024, so the single 2025 game is not
-- shown (there is nothing to compare it to), and 2015 is not shown because it is the first year.
-- Core Action Games Released Per Year With Year-Over-Year Percent Change
WITH yearly_games (release_year, num_games) AS
    (SELECT g.release_year,
            count(g.game_id)
     FROM games AS g JOIN genres AS ge
       ON g.genre_id = ge.genre_id
     WHERE ge.genre_name = 'Action'
       AND g.release_year BETWEEN 2000 AND 2025
     GROUP BY g.release_year)
SELECT cur.release_year,
       cur.num_games,
       prev.num_games AS prev_year_games,
       percent_change(cur.num_games, prev.num_games) AS pct_change
FROM yearly_games AS cur JOIN yearly_games AS prev
  ON cur.release_year = prev.release_year + 1
ORDER BY cur.release_year;



-- Query 5
-- Requirements: A (3 tables + subquery), B (HAVING), C (COUNT DISTINCT, GROUP BY), D (subquery inside HAVING)
-- Answers: "Which developers have the widest variety of action video games across platforms?"
-- For each developer, count the different platforms their games are on, and keep only developers whose games reach
-- EVERY platform in the platforms table. The subquery (SELECT count(platform_id) FROM platforms) means the query keeps
-- working if a platform such as VR is added later, instead of a hard-coded 3.
-- Developers Whose Core Action Games Cover Every Platform
SELECT c.company_name AS developer,
       count(DISTINCT g.game_id) AS num_games,
       count(DISTINCT gp.platform_id) AS platforms_covered
FROM games AS g JOIN companies AS c
  ON g.developer_id = c.company_id
JOIN game_platforms AS gp
  ON g.game_id = gp.game_id
GROUP BY c.company_name
HAVING count(DISTINCT gp.platform_id) = (SELECT count(platform_id)
                                         FROM platforms)
ORDER BY platforms_covered DESC, num_games DESC;


-- Query 6
-- Requirements: A (2 tables), B (WHERE + HAVING), C (corr, regr_slope, COUNT, GROUP BY)
-- A new question beyond the proposal: do critics and users agree?
-- corr() returns -1 to +1. regr_slope(y, x) is the change in Metacritic points for every 1 extra
-- star of user rating. Only games that HAVE a Metacritic score are counted by count(metacritic).
-- Correlation Between User Rating and Metacritic Score by Genre
SELECT ge.genre_name,
       count(g.metacritic) AS games_with_metacritic,
       round(CAST(corr(g.metacritic, g.rating) AS numeric), 2) AS correlation_r,
       round(CAST(regr_slope(g.metacritic, g.rating) AS numeric), 1) AS metacritic_points_per_star,
       round(CAST(regr_r2(g.metacritic, g.rating) AS numeric), 3) AS r_squared
FROM games AS g JOIN genres AS ge
  ON g.genre_id = ge.genre_id
WHERE g.metacritic >= 0
GROUP BY ge.genre_name
HAVING count(g.metacritic) >= 20
ORDER BY correlation_r DESC;


-- Query 7
-- Requirements: A (EXISTS subquery across 3 tables), B (WHERE), D (subquery)
-- Which developers have at least one game on mobile? EXISTS checks, for each company, whether a
-- matching row exists in the games/game_platforms/platforms join. It is used instead of IN because EXISTS stays correct
-- even if the subquery ever returns nulls.
-- Developers With at Least One Game Available on Mobile, and the Games
SELECT c.company_name AS developer,
       g.name AS mobile_game,
       g.release_year,
       g.rating
FROM companies AS c JOIN games AS g
  ON c.company_id = g.developer_id
WHERE EXISTS (SELECT gp.game_id
              FROM game_platforms AS gp JOIN platforms AS p
                ON gp.platform_id = p.platform_id
              WHERE gp.game_id = g.game_id
                AND p.platform_name = 'Mobile')
ORDER BY c.company_name, g.release_year;
