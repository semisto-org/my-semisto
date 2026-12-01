# L'aperçu riche d'un lien posté dans la Messagerie (#1445) : nom du site, titre,
# description et image, lus dans les balises Open Graph / Twitter Card de la page
# (repli sur `<title>` et la meta description).
#
# UNE carte par URL, partagée par tous les messages qui la citent : c'est le
# cache. Elle se remplit en job (`LinkPreviewJob`), jamais pendant la requête
# d'envoi. Une page qui ne répond pas, ou qui n'a rien d'utile à montrer, reste
# `failed` — pas d'aperçu — et ne sera retentée qu'après `RETENTE`.
#
# L'image n'est jamais servie depuis le site d'origine : elle est téléchargée
# (bornée, mêmes gardes anti-SSRF) et rangée dans ActiveStorage.
class LinkPreview < ApplicationRecord
  STATUSES = %w[pending ready failed].freeze
  FRAICHEUR = 7.days
  RETENTE = 1.day
  PAGE_MAX = 512.kilobytes
  IMAGE_MAX = 2.megabytes

  # Le transport vers le web, remplaçable : la suite de tests y pose un
  # transport qui refuse tout (`test/test_helper.rb`) — aucun test ne sort.
  cattr_accessor :fetcher

  has_one_attached :image
  has_many :campfire_lines, dependent: :nullify
  has_many :ping_messages, dependent: :nullify

  validates :url, :url_digest, presence: true
  validates :status, inclusion: { in: STATUSES }

  def self.digest(url) = Digest::SHA256.hexdigest(url)

  def self.pour(url)
    find_or_create_by!(url_digest: digest(url)) { |p| p.url = url }
  rescue ActiveRecord::RecordNotUnique
    find_by!(url_digest: digest(url))
  end

  def ready? = status == "ready"

  # Les champs texte d'une carte, ceux que le décodage Latin-1 a pu abîmer.
  TEXTES = %i[title description site_name].freeze
  # Un octet de tête UTF-8 (Ã, Â, â…) lu en Latin-1, suivi d'un octet de suite
  # lu de même (U+0080..U+00BF) : la trace exacte de l'erreur, que le français
  # correct ne produit pas.
  MOJIBAKE = /[\u00C2-\u00F4][\u0080-\u00BF]/

  # « conÃ§ois » → « conçois » : on refait les octets tels que libxml les a lus,
  # puis on les relit en UTF-8. Un texte sain, ou qui ne redevient pas de
  # l'UTF-8 valide, est rendu tel quel.
  def self.reparer_accents(texte)
    return texte unless texte.is_a?(String) && texte.match?(MOJIBAKE)

    repare = texte.encode("ISO-8859-1").force_encoding(Encoding::UTF_8)
    repare.valid_encoding? ? repare : texte
  rescue EncodingError
    texte
  end

  # Répare la carte en place, sans retourner sur le web. Rend true si elle a changé.
  def reparer_accents!
    corriges = TEXTES.to_h { |champ| [ champ, self.class.reparer_accents(self[champ]) ] }
                     .reject { |champ, valeur| valeur == self[champ] }
    return false if corriges.empty?

    update_columns(corriges)
    true
  end

  # Un lien Google (Docs, Sheets, Slides, Drive), reconnu à son adresse. Sa
  # carte se remplit par l'API Drive, pas par la page : un document privé ne
  # montre à un robot que la page de connexion de Google.
  def google
    return @google if defined?(@google) && @google_pour == url

    @google_pour = url
    @google = GoogleDrive::Lien.depuis(url)
  end

  def a_rafraichir?
    case status
    when "pending" then true
    # Une carte Google sans nom attend le jeton (ou l'accès au fichier) : elle
    # se retente comme un échec, pas une fois la semaine.
    when "ready"   then fetched_at.nil? || fetched_at < (google && title.blank? ? RETENTE : FRAICHEUR).ago
    else fetched_at.nil? || fetched_at < RETENTE.ago
    end
  end

  # Le domaine affiché quand la page ne dit pas son nom.
  def hote = URI.parse(url).host.to_s.delete_prefix("www.") rescue ""

  def nom_du_site = site_name.presence || hote

  # Va chercher la page et remplit la carte. Toute erreur réseau ou de contenu
  # se solde par `failed` : un aperçu manqué n'est jamais une erreur pour
  # l'utilisateur, le lien reste un lien.
  def rafraichir!(fetcher: self.class.fetcher || Fetcher.new)
    return rafraichir_google!(google) if google

    page = fetcher.get(url, accepte: ->(type) { type.in?(%w[text/html application/xhtml+xml]) }, max_octets: PAGE_MAX)
    meta = Parser.new(page.corps, base: page.url, charset: page.charset).meta
    if meta[:title].blank?
      update!(status: "failed", fetched_at: Time.current)
      return self
    end

    update!(status: "ready", fetched_at: Time.current, title: meta[:title], description: meta[:description],
            site_name: meta[:site_name])
    attacher_image(meta[:image], fetcher)
    self
  rescue Fetcher::Refus
    update!(status: "failed", fetched_at: Time.current)
    self
  end

  private

  # Toujours `ready` : même sans nom (pas de jeton, fichier non partagé avec
  # `google@semisto.org`), la carte montre le type et l'aperçu intégré, que
  # Google sert à chacun avec SA session. Un échec garde le nom déjà connu.
  def rafraichir_google!(lien)
    fichier = GoogleDrive.fichier(lien.id)
    update!(status: "ready", fetched_at: Time.current, site_name: lien.service, title: fichier.nom,
            description: description_google(fichier))
    if fichier.vignette
      extension = fichier.vignette.content_type.split("/").last.sub("jpeg", "jpg")
      image.attach(io: StringIO.new(fichier.vignette.corps), filename: "apercu.#{extension}", content_type: fichier.vignette.content_type)
    elsif image.attached?
      image.purge_later
    end
    self
  rescue GoogleDrive::Error => e
    Rails.logger.info("[aperçu Google] #{lien.genre} #{lien.id} : #{e.message}") unless e.is_a?(GoogleDrive::NotConfigured)
    update!(status: "ready", fetched_at: Time.current, site_name: lien.service)
    self
  end

  def description_google(fichier)
    return nil if fichier.modifie_le.nil?

    date = I18n.l(fichier.modifie_le.to_date, format: :long)
    if fichier.modifie_par
      I18n.t("ui.link_preview_google_modified_by", date:, name: fichier.modifie_par)
    else
      I18n.t("ui.link_preview_google_modified", date:)
    end
  end

  def attacher_image(url_image, fetcher)
    if url_image.blank?
      image.purge_later if image.attached?
      return
    end

    fichier = fetcher.get(url_image, accepte: ->(type) { type.in?(%w[image/jpeg image/png image/gif image/webp]) }, max_octets: IMAGE_MAX)
    # Une image tronquée à la borne serait illisible : on n'en garde pas.
    return if fichier.corps.bytesize >= IMAGE_MAX

    extension = fichier.content_type.split("/").last.sub("jpeg", "jpg")
    image.attach(io: StringIO.new(fichier.corps), filename: "apercu.#{extension}", content_type: fichier.content_type)
  rescue Fetcher::Refus
    nil
  end
end
