module GoogleDrive
  # Reconnaît un lien Google à sa seule ADRESSE — sans réseau, sans jeton — et
  # en tire le genre du document et son identifiant Drive.
  #
  #   docs.google.com/document/d/<id>/edit      → document
  #   docs.google.com/spreadsheets/d/<id>       → tableur
  #   docs.google.com/presentation/d/<id>       → presentation
  #   docs.google.com/forms/d/<id>              → formulaire
  #   docs.google.com/drawings/d/<id>           → dessin
  #   drive.google.com/file/d/<id>/view         → fichier
  #   drive.google.com/open?id=<id>             → fichier
  #   drive.google.com/drive/folders/<id>       → dossier
  #
  # Les variantes `/u/0/` (compte choisi) sont acceptées. Un formulaire PUBLIÉ
  # (`/forms/d/e/<id>`) porte un autre identifiant que celui de Drive : il n'est
  # pas reconnu, et retombe sur l'aperçu générique — sa page est publique.
  class Lien
    ID = /[A-Za-z0-9_-]{10,}/
    GENRES = %w[document tableur presentation formulaire dessin fichier dossier].freeze
    DOCS = { "document" => "document", "spreadsheets" => "tableur", "presentation" => "presentation",
             "forms" => "formulaire", "drawings" => "dessin" }.freeze
    # Le service qui s'affiche au-dessus du titre, comme le nom du site d'un
    # aperçu ordinaire. Ce sont des noms de produits : ils ne se traduisent pas.
    SERVICES = { "document" => "Google Docs", "tableur" => "Google Sheets", "presentation" => "Google Slides",
                 "formulaire" => "Google Forms", "dessin" => "Google Drawings" }.freeze

    attr_reader :genre, :id

    def self.depuis(url)
      uri = URI.parse(url.to_s)
      return nil unless uri.is_a?(URI::HTTP)

      chemin = uri.path.to_s.gsub(%r{/u/\d+(?=/)}, "")
      case uri.host.to_s.downcase
      when "docs.google.com"
        type, id = chemin.match(%r{\A/(document|spreadsheets|presentation|forms|drawings)/d/(#{ID})})&.captures
        new(DOCS[type], id) if id
      when "drive.google.com"
        if (id = chemin[%r{\A/file/d/(#{ID})}, 1]) then new("fichier", id)
        elsif (id = chemin[%r{\A/(?:drive/)?folders/(#{ID})}, 1]) then new("dossier", id)
        elsif chemin.in?(%w[/open /uc]) && (id = URI.decode_www_form(uri.query.to_s).to_h["id"].to_s[/\A#{ID}\z/])
          new("fichier", id)
        end
      end
    rescue URI::Error, ArgumentError
      nil
    end

    def initialize(genre, id)
      @genre = genre
      @id = id
    end

    def service = SERVICES.fetch(genre, "Google Drive")

    # L'aperçu intégré, servi par Google à la personne qui regarde, avec SA
    # session : Terranova ne voit jamais le contenu, et quelqu'un qui n'a pas
    # accès au document voit la page de connexion de Google, pas le document.
    def adresse_integree
      case genre
      when "dossier" then "https://drive.google.com/embeddedfolderview?id=#{id}#list"
      when "fichier" then "https://drive.google.com/file/d/#{id}/preview"
      when "formulaire" then "https://docs.google.com/forms/d/#{id}/viewform?embedded=true"
      else "https://docs.google.com/#{DOCS.key(genre)}/d/#{id}/preview"
      end
    end

    def ==(autre) = autre.is_a?(Lien) && autre.genre == genre && autre.id == id
  end
end
