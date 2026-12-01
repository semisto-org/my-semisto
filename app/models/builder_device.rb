# ISC-1141 (#1182) — L'APPAREIL, EN UNE LIGNE LISIBLE.
#
# Une chaîne d'`user_agent` est illisible et ne se montre pas à quelqu'un qui
# vient de signaler un bug. Ce qui sert au triage tient en trois mots : quel
# navigateur, quel système, quelle taille d'écran — « Chrome sur Mac · 1440×900 ».
#
# PAS DE GEM. Les bibliothèques de parsing d'UA portent des tables de centaines
# de motifs pour couvrir les robots, les consoles et les télévisions : on
# n'en a besoin d'aucun. Terranova est une app interne ouverte depuis un
# ordinateur ou un téléphone, et les cinq familles ci-dessous couvrent tout ce
# qu'on a jamais vu dans les journaux. Ce qui n'est pas reconnu se dit « Un
# navigateur » plutôt que de se déguiser en certitude.
#
# L'ORDRE DES TESTS EST LE FOND DU SUJET. Chaque navigateur ment dans son UA
# pour compatibilité : Edge contient `Chrome` ET `Safari`, Chrome contient
# `Safari`, Chrome sur iOS s'appelle `CriOS`. On va donc du plus spécifique au
# plus générique, et Safari n'est reconnu qu'en dernier — c'est le seul qui ne
# se réclame de personne d'autre.
class BuilderDevice
  NAVIGATEURS = [
    [ /Edg[A-Za-z]*\//, "Edge" ],
    [ /(?:Firefox|FxiOS)\//, "Firefox" ],
    [ /(?:CriOS|Chrome|Chromium)\//, "Chrome" ],
    [ /Safari\//, "Safari" ]
  ].freeze

  SYSTEMES = [
    [ /iPhone/, "iPhone" ],
    [ /iPad/, "iPad" ],
    [ /Android/, "Android" ],
    [ /(?:Macintosh|Mac OS X)/, "Mac" ],
    [ /Windows/, "Windows" ],
    [ /(?:X11|Linux)/, "Linux" ]
  ].freeze

  # « Chrome sur Mac · 1440×900 ». Nil si l'on ne sait RIEN — ni le navigateur,
  # ni le système, ni la taille : l'appelant affiche alors « contexte inconnu »
  # plutôt qu'une ligne vide qui ferait croire à un défaut d'affichage.
  def self.describe(user_agent, viewport = nil)
    ua = user_agent.to_s
    taille = viewport.to_s.strip.presence
    navigateur = NAVIGATEURS.find { |motif, _| ua.match?(motif) }&.last
    systeme = SYSTEMES.find { |motif, _| ua.match?(motif) }&.last
    return taille if navigateur.nil? && systeme.nil?

    appareil =
      if navigateur && systeme then I18n.t("builder.device.on", browser: navigateur, system: systeme)
      else navigateur || systeme
      end
    [ appareil, taille ].compact.join(" · ")
  end
end
