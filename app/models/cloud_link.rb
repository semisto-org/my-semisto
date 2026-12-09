# ISC-157 — A link to a file held in an external service ("Or link to files from…").
# A standard recordable: it lives in a Vault, opens in its origin service, and inherits
# the shared spine (comments, boosts, trash, move/copy, public link, change log).
class CloudLink < ApplicationRecord
  include Recordable
  include PiecesRichesSures # notes riches : pièces triées à l'écriture, v1 comprise
  has_rich_text :notes

  validates :url, presence: true
  # Durcissement : un lien cloud est une adresse http(s) (cf. UrlWeb), contrôlé
  # quand l'adresse change.
  include UrlWeb
  url_web :url

  # #817 — LE REGISTRE DES SERVICES. La colonne `service` existait et le contrôleur
  # la permettait, mais aucun formulaire ne la posait : elle était vide partout, et
  # rien ne distinguait un lien Drive d'un lien Figma dans un coffre qui en compte
  # trente.
  #
  # Chaque entrée porte son libellé, les hôtes qui la trahissent, et sa couleur de
  # marque. Le glyphe est un MONOGRAMME sur cette couleur — pas le logo officiel :
  # embarquer des marques déposées dans le dépôt est une décision de licence et de
  # design qui appartient à Michael, pas un détail d'implémentation. Reconnaissable,
  # cohérent, et remplaçable par de vrais logos sans toucher au reste.
  SERVICES = {
    "google_drive" => { label: "Google Drive",  hosts: %w[drive.google.com docs.google.com sheets.google.com slides.google.com], color: "#1a73e8", mark: "D" },
    "dropbox"      => { label: "Dropbox",       hosts: %w[dropbox.com www.dropbox.com],                                          color: "#0061ff", mark: "Db" },
    "notion"       => { label: "Notion",        hosts: %w[notion.so www.notion.so notion.site],                                  color: "#191919", mark: "N" },
    "figma"        => { label: "Figma",         hosts: %w[figma.com www.figma.com],                                              color: "#a259ff", mark: "F" },
    "onedrive"     => { label: "OneDrive",      hosts: %w[onedrive.live.com sharepoint.com 1drv.ms],                             color: "#0364b8", mark: "O" },
    "nextcloud"    => { label: "Nextcloud",     hosts: %w[nextcloud.com cloud.semisto.org],                                      color: "#0082c9", mark: "Nc" },
    "github"       => { label: "GitHub",        hosts: %w[github.com gist.github.com],                                           color: "#24292f", mark: "Gh" },
    "youtube"      => { label: "YouTube",       hosts: %w[youtube.com www.youtube.com youtu.be],                                 color: "#ff0000", mark: "Yt" },
    "other"        => { label: nil,             hosts: [],                                                                       color: "#78716c", mark: "↗" }
  }.freeze

  SERVICE_KEYS = SERVICES.keys.freeze

  # PAS de `validates :inclusion` sur `service`, et c'est délibéré. La colonne est
  # libre depuis toujours — l'API la `permit` sans contrainte, et des valeurs hors
  # registre existent déjà en base (« google_docs »). Poser la validation
  # maintenant rendrait ces enregistrements INVALIDES : la prochaine sauvegarde
  # d'un lien créé l'an dernier échouerait, pour un champ que personne n'a touché.
  # Le registre DÉCRIT ce qu'on sait reconnaître ; il ne police pas la colonne.

  # La DÉDUCTION est le défaut, la saisie une surcharge : personne n'a envie de
  # choisir « Google Drive » dans une liste après avoir collé une URL qui commence
  # par `drive.google.com`. Comparaison sur le SUFFIXE d'hôte, pour que
  # `equipe.sharepoint.com` compte comme SharePoint.
  def self.detect_service(url)
    hote = begin
      URI.parse(url.to_s.strip).host.to_s.downcase.delete_prefix("www.")
    rescue URI::InvalidURIError
      ""
    end
    return nil if hote.blank?

    SERVICES.each do |cle, config|
      next if config[:hosts].empty?
      return cle if config[:hosts].any? { |h| hote == h.delete_prefix("www.") || hote.end_with?(".#{h.delete_prefix('www.')}") }
    end
    nil
  end

  # `nil` quand ni l'un ni l'autre — une carte sans badge plutôt qu'un badge
  # « Autre » qui n'apprend rien.
  # Le service EFFECTIF : celui qu'on a choisi S'IL EST CONNU, sinon celui que
  # l'URL trahit. Une valeur hors registre (donnée ancienne, saisie d'API) ne
  # bloque rien : on retombe sur la déduction, et « google_docs » posé jadis
  # obtient quand même sa pastille Drive par son hôte.
  def effective_service
    return service if service.present? && SERVICES.key?(service)

    self.class.detect_service(url)
  end

  def service_config = SERVICES[effective_service]
  # Le libellé d'« autre » vient de l'i18n : un service inconnu se nomme dans la
  # langue de l'écran, pas en anglais figé dans une constante.
  def service_label = service_config && (service_config[:label] || I18n.t("ui.cloud_service_other"))

  # ── Parité interface ↔ API (2026-10-05) — les deux gestes de l'écran ────────

  # ISC-157 — poser un lien dans un coffre, avec le même choix « qui est
  # prévenu » qu'un document. Sans titre, le lien se nomme par son URL.
  def self.post!(vault, creator:, url:, service:, notes:, title:, notify: nil, notify_user_ids: nil)
    recording = Recording.compose!(
      bucket: vault.bucket, creator: creator, parent: vault,
      recordable: new(url: url, service: service, notes: notes),
      title: title.presence || url
    )
    recording.subscribe!(creator)
    recording.record_event!(actor: creator, action: "created")
    PostNotification.call(recording, actor: creator, kind: "cloud_link", mode: notify, user_ids: notify_user_ids)
    recording
  end

  NOTES_INCHANGEES = Object.new.freeze

  # #817 — corriger un lien : URL, service, notes et titre d'un seul tenant. Un
  # titre vidé retombe sur l'URL, comme à la création.
  # `notes:` absent laisse le texte tel quel (pas de réécriture : mentions et
  # images distantes restent intactes).
  def revise!(actor:, url:, service:, title:, notes: NOTES_INCHANGEES)
    transaction do
      attrs = { url: url, service: service }
      attrs[:notes] = notes unless notes.equal?(NOTES_INCHANGEES)
      update!(attrs)
      recording.update!(title: title.to_s.strip.presence || self.url)
    end
    recording.record_event!(actor: actor, action: "updated")
    recording
  end
end
