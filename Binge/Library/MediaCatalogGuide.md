# Writing a binge.json for a whole media folder

These are instructions for an AI assistant. Binge is a video player that organises movies and TV from the files on disk. A `binge.json` at the top of a media folder tells it what every movie and series is, and which category to show it in.

## What to do

1. List every video in the folder and all its subfolders, with a script: there may be thousands. **Read-only:** never rename, move, change or delete anything. The only file to create (or replace) is `binge.json`, at the top of the folder you were given.
2. Skip folders that aren't video: music, books, photos, system folders, recycle bins.
3. Work out what each title is from its folder and file names. Look it up if you can, and don't trust the names: they can be misspelled or missing the year.
4. Build the file **with a script, in batches** (50 titles at a time, say), saving as you go, so nothing is lost if you're cut off. Let a JSON library write it. Don't type out 500 titles by hand in one go.
5. Check your work with a script (see the end).

List each movie. For a series, name its folder: **don't list the episodes** unless their file names don't give a season and episode.

## The file

UTF-8 JSON, no comments, no trailing commas:

```json
{
  "binge": 2,
  "titles": [
    {
      "type": "movie",
      "title": "Example Movie",
      "year": 1999,
      "category": "Movies",
      "file": "Movies/Example.Movie.1999.1080p/example.movie.mkv",
      "extras": ["Movies/Example.Movie.1999.1080p/Featurettes"],
      "overview": "One or two sentences, without spoilers.",
      "genres": ["Comedy", "Drama"],
      "director": "A Director",
      "cast": ["First Actor", "Second Actor"]
    },
    {
      "type": "movie",
      "title": "Example Live",
      "year": 2011,
      "category": "Comedy Specials",
      "file": "Comedy Specials/Example_Live_HD.mp4"
    },
    {
      "type": "series",
      "title": "Example Show",
      "year": 2005,
      "category": "TV Shows",
      "folder": "TV Shows/Example Show",
      "overview": "One or two sentences, without spoilers.",
      "genres": ["Comedy"],
      "network": "Example Network",
      "cast": ["Third Actor as A Character"]
    },
    {
      "type": "series",
      "title": "Example Docuseries",
      "year": 2021,
      "category": "Documentaries",
      "folder": "Documentaries/Example Docuseries",
      "episodes": [
        {"file": "Documentaries/Example Docuseries/one.mp4", "season": 1, "episode": 1, "title": "The First One"}
      ]
    }
  ],
  "ignore": ["Movies/Example.Movie.1999.1080p/rarbg-promo.mp4"]
}
```

Every path is relative to `binge.json`, with `/` between folders, spelled exactly as it is on disk. Never an absolute path, and never `..`.

### Every title

| Key | Needed? | What it is |
|---|---|---|
| `type` | yes | `"movie"` for anything that's one film, including comedy specials, concerts and one-off documentaries. `"series"` for anything in episodes, including documentary series. |
| `title` | yes | Its usual name, without the year. Correct misspellings. |
| `year` | no | The year it first came out, as a number. Give it whenever you know it: it tells remakes apart. |
| `category` | yes | `"Movies"`, `"TV Shows"`, `"Comedy Specials"` or `"Documentaries"`. Go by what it really is, not just its folder: a documentary kept among the movies is a documentary. Make another category (`"Concerts"`, say) only for several titles that fit none of these. |
| `overview` | no | What it's about, in your own words. No spoilers. |
| `genres` | no | Up to three. |
| `cast` | no | Up to five. |
| `poster` | no | A JPEG or PNG in the folder, upright (2:3). Only a real poster that's really there, not a download site's banner. |

### Movies

| Key | Needed? | What it is |
|---|---|---|
| `file` | yes | The movie's video. If it's split over several files, use `files` instead: a list, in order. |
| `extras` | no | Trailers, deleted scenes, making-ofs: a list of videos, or of folders that hold nothing else. |
| `director` | no | Its director. |

Two copies of a movie (1080p and 4K, say) are two entries with the same title and year. Binge shows them as one. Each film in a box set or franchise folder is its own entry.

### Series

| Key | Needed? | What it is |
|---|---|---|
| `folder` | yes | The folder holding all of the series' seasons. If it's spread over several, use `folders`: a list. |
| `network` | no | The channel or service it first aired on. |
| `episodes` | no | Only for videos whose file names don't make the season and episode clear ("S01E02", "1x02" and "Season 1 Episode 2" are clear). Each needs `file`, `season` and `episode`, and can have `title`, `overview` and `airDate` (`"YYYY-MM-DD"`). Use season `0` for specials. |

A series' folder can also have its own `binge.json` with details of each episode. Leave those alone. They win over this file, except for `category`.

### Videos to hide

`ignore` lists samples, promo clips and other junk that nobody would want to watch, as files or as folders. When in doubt, don't hide it.

## Rules

- **Never guess.** Leave a key out if you aren't sure of it. A missing summary is fine; a wrong one isn't.
- **Never list a file or folder that isn't there.**
- If you can't tell what a video is, leave it out and say so at the end.
- If there's already a `binge.json` here, keep what's right in it, then add what's new and remove what's gone.

## Check your work

Check these with a script before you finish:

1. The file parses as JSON, and is under 5 MB.
2. Every `file`, `files`, `extras`, `folder`, `poster` and `ignore` path exists on disk.
3. No video is in two entries.
4. Every video is listed, inside a listed series' folder, ignored, or in your list of ones you couldn't place.

Then say how many titles are in each category, what you left out and why, and anything you weren't sure of. Tell the person to click **Rescan** in Binge (⌘R). If Binge shows error BG-207, its details say what to fix.
