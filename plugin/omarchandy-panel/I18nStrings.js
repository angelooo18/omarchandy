.pragma library

var CATALOGS = {
  en: {
    "tooltip.idle": "Omarchandy — Ready (Right Alt or Alt + Space)",
    "tooltip.recording": "Omarchandy — Listening...",
    "tooltip.transcribing": "Omarchandy — Transcribing...",
    "tooltip.loading": "Omarchandy — Loading model...",
    "status.ready": "Ready",
    "status.recording": "Listening",
    "status.transcribing": "Transcribing",
    "status.loading": "Loading model",
    "overlay.listening": "Listening",
    "overlay.transcribing": "Transcribing...",
    "overlay.loading": "Loading model...",
    "overlay.escHint": "Esc",
    "popup.model": "Model",
    "popup.noModel": "No model installed",
    "popup.language": "Language",
    "popup.langAuto": "Auto",
    "popup.pillOn": "Recording pill: On",
    "popup.pillOff": "Recording pill: Off",
    "popup.lastTranscript": "Last dictation (click to copy)",
    "popup.copied": "Copied to clipboard",
    "popup.startDictation": "Start dictation",
    "popup.stopDictation": "Stop dictation",
    "popup.cancel": "Cancel",
    "popup.openSettings": "Open Omarchandy"
  },
  es: {
    "tooltip.idle": "Omarchandy — Listo (Right Alt o Alt + Space)",
    "tooltip.recording": "Omarchandy — Escuchando...",
    "tooltip.transcribing": "Omarchandy — Transcribiendo...",
    "tooltip.loading": "Omarchandy — Cargando modelo...",
    "status.ready": "Listo",
    "status.recording": "Escuchando",
    "status.transcribing": "Transcribiendo",
    "status.loading": "Cargando modelo",
    "overlay.listening": "Escuchando",
    "overlay.transcribing": "Transcribiendo...",
    "overlay.loading": "Cargando modelo...",
    "overlay.escHint": "Esc",
    "popup.model": "Modelo",
    "popup.noModel": "Sin modelo instalado",
    "popup.language": "Idioma",
    "popup.langAuto": "Auto",
    "popup.pillOn": "Pill de grabación: Activada",
    "popup.pillOff": "Pill de grabación: Desactivada",
    "popup.lastTranscript": "Último dictado (clic para copiar)",
    "popup.copied": "Copiado al portapapeles",
    "popup.startDictation": "Iniciar dictado",
    "popup.stopDictation": "Detener dictado",
    "popup.cancel": "Cancelar",
    "popup.openSettings": "Abrir Omarchandy"
  },
  da: {
    "tooltip.idle": "Omarchandy — Klar (Right Alt eller Alt + Space)",
    "tooltip.recording": "Omarchandy — Lytter...",
    "tooltip.transcribing": "Omarchandy — Transskriberer...",
    "tooltip.loading": "Omarchandy — Indlæser model...",
    "status.ready": "Klar",
    "status.recording": "Lytter",
    "status.transcribing": "Transskriberer",
    "status.loading": "Indlæser model",
    "overlay.listening": "Lytter",
    "overlay.transcribing": "Transskriberer...",
    "overlay.loading": "Indlæser model...",
    "overlay.escHint": "Esc",
    "popup.model": "Model",
    "popup.noModel": "Ingen model installeret",
    "popup.language": "Sprog",
    "popup.langAuto": "Auto",
    "popup.pillOn": "Optagepille: Til",
    "popup.pillOff": "Optagepille: Fra",
    "popup.lastTranscript": "Seneste diktering (klik for at kopiere)",
    "popup.copied": "Kopieret til udklipsholder",
    "popup.startDictation": "Start diktering",
    "popup.stopDictation": "Stop diktering",
    "popup.cancel": "Annuller",
    "popup.openSettings": "Åbn Omarchandy"
  }
};

function t(language, key) {
  var lang = String(language || "en").trim();
  var base = lang.split("-")[0].toLowerCase();
  var table = CATALOGS[lang] || CATALOGS[base] || CATALOGS.en;
  if (table && typeof table[key] === "string" && table[key].length > 0)
    return table[key];
  if (CATALOGS.en && typeof CATALOGS.en[key] === "string")
    return CATALOGS.en[key];
  return key;
}
