CREATE TABLE IF NOT EXISTS migration (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS audio (
  id INTEGER PRIMARY KEY,
  kind TEXT NOT NULL,
  title_key TEXT NOT NULL,
  language TEXT NOT NULL,
  category TEXT NOT NULL,
  country TEXT NOT NULL,
  payload TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS audio_title ON audio(kind, title_key, id);
CREATE INDEX IF NOT EXISTS audio_language ON audio(kind, language, title_key, id);
CREATE INDEX IF NOT EXISTS audio_category ON audio(kind, category, title_key, id);
CREATE INDEX IF NOT EXISTS audio_country ON audio(kind, country, title_key, id);
CREATE INDEX IF NOT EXISTS audio_lang_cat ON audio(kind, language, category, title_key, id);
