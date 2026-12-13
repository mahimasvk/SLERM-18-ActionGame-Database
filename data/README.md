# Dataset

This directory contains the original and manually collected datasets used to build the Action Video Games Database.

## Files

| File | Description |
|---|---|
| `game_dataset.csv` | Original RAWG dataset containing 1,000 video games and 14 attributes. |
| `INST123 Project - Remaining Columns.xlsx` | Manually collected developer and publisher information for all 109 action games, including company frequency counts. |

## Dataset Overview

| Category | Count |
|---|---:|
| Original video games | 1,000 |
| Filtered action games | 109 |
| Unique developers | 80 |
| Unique publishers | 52 |
| Target release period | 2000–2025 |

## Data Dictionary

### Original Dataset

| Column | Description |
|---|---|
| `name` | Video game title |
| `primary_genre` | Primary game genre |
| `rating` | User review score |
| `ratings_count` | Number of user ratings |
| `release_year` | Year of release |
| `metacritic` | Metacritic review score |
| `playtime` | Recorded playtime |
| `genre_count` | Number of associated genres |
| `game_type` | Player mode |
| `platform_count` | Number of supported platforms |
| `pc` | PC availability |
| `console` | Console availability |
| `mobile` | Mobile availability |
| `esrb_rating` | ESRB age classification |

### Developer and Publisher Dataset

| Column | Description |
|---|---|
| `name` | Video game title |
| `Developer Studio Name` | Studio responsible for developing the game |
| `Publisher Name` | Company responsible for publishing the game |

The spreadsheet also contains frequency counts for each developer and publisher.

## Data Processing

1. Obtained the original video game dataset from a public GitHub repository containing RAWG data.
2. Imported the CSV into PostgreSQL using the `COPY` command.
3. Filtered the dataset to action games released between 2000 and 2025.
4. Manually researched developer and publisher information for each of the 109 action games.
5. Identified 80 unique developers and 52 unique publishers for use in separate relational tables.

## Data Quality and Limitations

- Developer and publisher information is complete for all 109 selected games.
- Some attributes in the original dataset have missing values, including Metacritic scores and ESRB ratings.
- Most games in the original dataset were released between 2015 and 2021.
- Platform availability in the original dataset is categorized as PC, console, or mobile.
- The dataset is a sample and does not represent every action game released between 2000 and 2025.
- Each game is assigned one developer and one publisher in the supplemental dataset.

## Data Sources

- [RAWG Video Game Dataset](https://github.com/nathanyjones/rawg-video-game-dataset)
- [Wikipedia](https://www.wikipedia.org/)
- [SteamDB](https://steamdb.info/)
- [Anime News Network](https://www.animenewsnetwork.com/)
