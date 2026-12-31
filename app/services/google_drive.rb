# L'APERÇU DES LIENS GOOGLE (Docs, Sheets, Slides, Drive) dans la Messagerie.
#
# Les documents de Semisto vivent dans un Drive partagé : ils sont PRIVÉS, et
# la page d'un lien Google, lue sans être connecté, ne dit que « Connexion ».
# L'aperçu générique (#1445, Open Graph) n'a donc rien à montrer. Ce module
# demande à l'API Drive, au nom de `google@semisto.org`, le NOM du fichier, son
# type et sa dernière modification — rien de son contenu.
#
# ── Le même compte et le même jeton que Meet et Agenda ──────────────────────
# Les trois variables sont celles de `GoogleMeet::Config` (un compte, un jeton
# de rafraîchissement, plusieurs droits). Le droit ajouté est
# `drive.metadata.readonly` : LIRE LES MÉTADONNÉES, jamais le contenu, jamais
# écrire. Même raisonnement que `Plans/GoogleMeet.md`, § « Ce qu'on N'ajoute PAS
# au jeton » : le rayon d'une fuite, c'est ce que le jeton a le DROIT de faire.
#
# ── Sans configuration, la carte existe quand même ──────────────────────────
# Le lien se reconnaît à son adresse (`GoogleDrive::LinkItem`), sans réseau : la
# carte montre l'icône du type (le titre est alors « Document ») et un bouton
# d'aperçu intégré, qui s'affiche dans le navigateur de la personne avec SA
# session Google. Le nom du fichier n'arrive qu'avec le jeton.
#
# Marche à suivre d'activation : `Plans/GoogleDrive.md`.
module GoogleDrive
  class Error < StandardError
    # Caviardé à la racine, comme Meet et Agenda : ce sont les mêmes secrets.
    def initialize(message = nil)
      message.nil? ? super() : super(GoogleMeet::Config.caviarder(message))
    end
  end

  class NotConfigured < Error
    def initialize(missing = GoogleMeet::Config.missing)
      super("Google Drive n'est pas configuré : #{Array(missing).join(' · ')}")
    end
  end

  class ApiError < Error
    def initialize(message = nil, code: nil)
      @code = code
      super(message)
    end

    attr_reader :code
  end

  module Config
    DEFAULT_FILES_URL = "https://www.googleapis.com/drive/v3/files".freeze
    DEFAULT_SCOPE = "https://www.googleapis.com/auth/drive.metadata.readonly".freeze

    module_function

    def files_url = ENV.fetch("GOOGLE_DRIVE_FILES_URL", DEFAULT_FILES_URL)
    def scope = ENV.fetch("GOOGLE_DRIVE_SCOPE", DEFAULT_SCOPE)
    def available? = GoogleMeet::Config.available?
  end

  # Le transport vers Google, remplaçable : les tests y posent un double.
  mattr_accessor :transport

  module_function

  # Les métadonnées d'un fichier (`Client::FileItem`). Lève `NotConfigured` sans
  # jeton, `ApiError` quand Google refuse (fichier introuvable ou non partagé
  # avec `google@semisto.org`, droit manquant…).
  def fichier(id) = Client.new(transport: transport || Transport.new).fichier(id)
end
