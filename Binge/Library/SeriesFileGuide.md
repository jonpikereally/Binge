# Writing a binge.json for a TV series

These are instructions for an AI assistant. Binge is a video player that organises TV series from the files on disk. A `binge.json` in a series' folder tells it exactly what the series is, which video is which episode, and what each one is about.

## What to do

1. List every video file in the folder and all its subfolders. Read-only: never rename, move, change or delete anything. The only file to create (or replace) is `binge.json`, plus a poster picture if you're asked for one.
2. Work out which series it is from the folder and file names. If it could be more than one series (a remake, say), ask before going on.
3. Match each video to its season and episode. File names can be wrong, incomplete or in a different order (DVD order, for example), so check them against a reliable episode list if you can look one up.
4. Write `binge.json` in the series' own folder: the one that holds the season folders, not inside a season folder.
5. Check your work (see the end).

One `binge.json` describes one series, and covers every video in its folder and below. If the folder you were given holds several series, write one file inside each series' folder, and none in the folder that holds them all.

## The file

UTF-8 JSON, no comments, no trailing commas:

```json
{
  "binge": 1,
  "title": "Example Show",
  "year": 2009,
  "overview": "Two or three sentences about the series, without spoilers.",
  "genres": ["Comedy", "Drama"],
  "network": "Example Network",
  "cast": ["First Actor as A Character", "Second Actor as Another Character"],
  "episodes": [
    {
      "file": "Season 1/Example Show S01E01.mkv",
      "season": 1,
      "episode": 1,
      "title": "Pilot",
      "overview": "One or two sentences about the episode, without spoilers.",
      "airDate": "2009-09-17"
    },
    {
      "file": "Season 1/Example Show S01E02-E03.mkv",
      "season": 1,
      "episode": 2,
      "lastEpisode": 3,
      "title": "A Double Episode"
    },
    {
      "file": "Extras/Behind the scenes.mkv",
      "season": 0,
      "episode": 1,
      "title": "Behind the Scenes"
    }
  ]
}
```

### The series

| Key | Needed? | What it is |
|---|---|---|
| `binge` | yes | The format's version. Always `1`. |
| `title` | yes | The series' usual name, without the year. |
| `year` | no | The year it first aired, as a number. |
| `overview` | no | What it's about, in two or three sentences. No spoilers. |
| `genres` | no | Up to four. |
| `network` | no | The channel or service it first aired on. |
| `cast` | no | Up to eight main cast members, as `"Actor as Character"`. |
| `poster` | no | A JPEG or PNG in this folder, upright (2:3), e.g. `"poster.jpg"`. Only if the picture is really there. |
| `episodes` | yes | One entry for each video file. |

### Each episode

| Key | Needed? | What it is |
|---|---|---|
| `file` | yes | The video's path relative to `binge.json`, with `/` between folders, spelled exactly as it is on disk including the extension. Never an absolute path, and never `..`. |
| `season` | yes | A number. `0` for specials and extras. |
| `episode` | yes | A number within the season. Number extras 1, 2, 3… in season 0. |
| `lastEpisode` | no | Only when one file holds several episodes: the last one's number. |
| `title` | no | The episode's title only, without the series' name or numbers. |
| `overview` | no | One or two sentences, with no spoilers for this or later episodes. |
| `airDate` | no | When it first aired, as `"YYYY-MM-DD"`. |

## Rules

- **Never guess.** Leave a key out if you aren't sure of it. A missing summary is fine; a wrong one isn't.
- **Every video gets one entry**, and every `file` must exist. Don't list episodes that aren't there.
- If you can't tell what a video is, leave it out of the file and say so at the end. Binge then goes by its file name.
- Write overviews in your own words.
- If there's already a `binge.json`, keep what's right in it, then fix and add to it.

## Check your work

Before you finish, check these with a script if you can run one:

1. The file parses as JSON.
2. Every `file` exists on disk, and none is listed twice.
3. Every video in the folder has an entry, or is in your list of ones you couldn't place.
4. No two entries have the same season and episode, unless there really are two copies.

Then say how many episodes you listed, which videos you left out and why, and anything you weren't sure of. Tell the person to click **Rescan** in Binge (⌘R) to see it. If Binge shows error BG-207, its details say what to fix.
