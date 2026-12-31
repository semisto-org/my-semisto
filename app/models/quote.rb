# 7b.4-V1.x T3 (ISC-520, D7) — un DEVIS de projet design. Recordable du projet
# (commentable, dans l'activité, à la corbeille) ; ses lignes sont ses enfants
# de spine. La facturation et l'encaissement restent Administratio : ici on
# chiffre et on fait signer, on n'encaisse pas.
#
# Les totaux se CALCULENT des lignes — une seule vérité. Un devis importé du
# legacy sans ses lignes garde ses montants d'origine en repli (le legacy réel
# porte 24 devis pour 7 lignes) : afficher 0 € serait un mensonge.
class Quote < ApplicationRecord
  include Recordable

  STATUSES = %w[draft sent accepted].freeze

  validates :status, inclusion: { in: STATUSES }
  validates :version, numericality: { greater_than: 0 }

  def draft? = status == "draft"
  def sent? = status == "sent"
  def accepted? = status == "accepted"

  # LE TITRE PAR DÉFAUT NE BÉGAIE PAS.
  #
  # « Jardin-forêt — %{project} » se lisait « Jardin-forêt — Jardin-forêt du
  # Coteau — Yvoir » : dans ce hub, les sept designs sur sept commencent par
  # « Jardin-forêt », c'est la convention de nommage. Le titre part chez le
  # client — sur sa page, dans son courriel — et il portait deux fois le même
  # mot et deux tirets cadratins.
  #
  # La comparaison ignore la casse, les accents et la ponctuation : « Jardin
  # forêt Dupont » dit la même chose que « Jardin-forêt Dupont ».
  def self.default_title(project_name)
    name = project_name.to_s.strip
    prefix = I18n.t("conceptio.quotes.title_prefix")
    return name if name.blank? || comparison_key(name).start_with?(comparison_key(prefix))
    I18n.t("conceptio.quotes.default_title", prefix: prefix, project: name)
  end

  def self.comparison_key(text) = I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]/, "")
  private_class_method :comparison_key

  # ── L'ÉMETTEUR (réponse 8 : « Toujours Semisto ASBL ») ────────────────────
  # La structure PAR DÉFAUT du hub — c'est elle qui facture, c'est elle qui
  # signe. On la résout plutôt que d'écrire « Semisto ASBL » en dur : le jour où
  # un hub émet sous une autre entité, le devis suit sans qu'on y touche.
  def issuer
    hub = recording&.bucket&.hub
    hub && Structure.default_for(hub)
  end

  # ── LES TERMES (réponses 6 et 7) ──────────────────────────────────────────
  # L'acompte est FIGÉ sur le devis à sa création : un devis envoyé à 50 % ne se
  # relit pas à 30 % parce que la politique du hub a changé entre-temps.
  def deposit_cents
    percent = deposit_percent.to_i
    return 0 unless percent.positive?
    (total_cents * percent / 100.0).round
  end

  def deposit? = deposit_percent.to_i.positive?

  # « Périmé » et non « invalide » : un devis dont la date est passée reste un
  # document, il ne se met pas à mentir — l'écran le dit, c'est tout.
  def expired?(on: Date.current) = valid_until.present? && valid_until < on

  # Qui a accepté : le porteur depuis sa page, ou l'équipe pour un accord reçu
  # ailleurs (réponse 2 — les deux chemins sont ouverts).
  def accepted_by_holder? = accepted_via == "holder"

  def acceptance_label
    return nil unless accepted?
    key = accepted_by_holder? ? "by_holder" : "by_team"
    I18n.t("conceptio.quotes.acceptance.#{key}",
           name: accepted_by_name.presence || I18n.t("conceptio.quotes.acceptance.unknown_name"),
           date: accepted_on ? I18n.l(accepted_on, format: :long) : "")
  end

  # UN DEVIS SORTI DU BROUILLON NE SE RÉÉCRIT PAS.
  #
  # La règle était déjà énoncée dans ce fichier (« un devis envoyé ne se réécrit
  # pas », au-dessus de `next_version_attributes`) et l'outil offre « Nouvelle
  # version » pour ça — mais rien ne l'appliquait : l'écran laissait modifier
  # désignation, quantité et prix, retirer des lignes et en ajouter sur un devis
  # ACCEPTÉ, c'est-à-dire sur un devis dont la recette est déjà déposée dans
  # Administratio. Deux minutes de saisie et les deux chiffres divergeaient, sans
  # rien pour le signaler.
  #
  # La garde vit sur le MODÈLE et non au contrôleur : l'API privée écrit sur les
  # recordables par une route polymorphe, un verrou d'écran s'y contournerait.
  def editable? = draft?

  # Parité interface ↔ API — les TERMES d'un devis en brouillon (validité,
  # commentaire au client, taux de TVA). Chaque clé n'est écrite que si elle est
  # présente ; un taux de TVA hors des options du hub est ignoré. Le verrou
  # (`editable?`) est vérifié par l'appelant AVANT, pour qu'il puisse dire
  # pourquoi il refuse.
  def update_terms!(attrs, hub:)
    attrs = attrs.to_h.stringify_keys
    changes = {}
    changes[:valid_until] = attrs["valid_until"].presence if attrs.key?("valid_until")
    changes[:client_comment] = attrs["client_comment"] if attrs.key?("client_comment")
    changes[:vat_rate] = attrs["vat_rate"] if hub.vat_rate_options.include?(attrs["vat_rate"])
    update!(changes)
  end

  def status_label = I18n.t("conceptio.quotes.statuses.#{status}")

  # ── Les lignes (enfants de spine) ─────────────────────────────────────────
  def line_recordings
    recording ? recording.children.active.where(recordable_type: "QuoteLine").preload(:recordable) : Recording.none
  end

  def lines = line_recordings.map(&:recordable).sort_by { |l| [ l.position, l.id ] }

  # ── L'argent ──────────────────────────────────────────────────────────────
  # Priorité aux lignes ; à défaut, les montants repris du legacy.
  def subtotal_cents
    own = lines.sum(&:total_cents)
    own.positive? || legacy_subtotal_cents.nil? ? own : legacy_subtotal_cents
  end

  def vat_cents
    return total_from_legacy_vat if from_legacy_amounts?
    (subtotal_cents * vat_multiplier).round
  end

  def total_cents = subtotal_cents + vat_cents

  # Vrai quand les montants affichés ne viennent PAS des lignes : l'écran doit
  # le dire, sinon le chiffre a l'air d'être le résultat d'un calcul qu'on
  # pourrait refaire.
  def from_legacy_amounts? = lines.none? && legacy_subtotal_cents.present?

  def vat_multiplier
    return 0.to_d if Revenue::ZERO_VAT.include?(vat_rate)
    vat_rate.to_d / 100
  end

  # ── Le cycle de vie ───────────────────────────────────────────────────────

  # ENVOYER N'EST PAS UN GESTE À UN COUP.
  #
  # Le bouton ne s'offrait qu'au brouillon, et l'envoi était donc irréversible :
  # un courriel qui rebondit, une adresse fautive, un porteur ajouté APRÈS coup
  # (le geste est explicitement permis sans porteur — il remet alors le devis à
  # la main) et le devis ne pouvait plus jamais partir. C'est une impasse, pas
  # une garde.
  #
  # La vraie garde est ailleurs : on ne renvoie pas un devis DÉJÀ ACCEPTÉ. Sans
  # elle, `send!` faisait redescendre le statut à « Envoyé » en laissant la date
  # d'acceptation, le nom du signataire et la recette Administratio en place —
  # l'écran affichait alors « Envoyé » à côté de « Accepté le 13 août », et le
  # client recevait un second courriel pour signer ce qu'il avait déjà signé.
  # Elle vit au modèle, pas au contrôleur : l'API polymorphe atteint le
  # recordable sans passer par l'écran.
  def sendable? = !accepted?

  # Rien à proposer : ni ligne, ni montant repris du legacy. Le geste reste
  # possible — l'écran demande confirmation — mais il ne part plus par mégarde.
  def empty? = lines.none? && !from_legacy_amounts?

  def send!(on: Date.current)
    raise ActiveRecord::RecordInvalid.new(self) unless sendable?
    # `sent_on` garde sa PREMIÈRE date : c'est elle qui fait courir la validité.
    update!(status: "sent", sent_on: sent_on || on)
  end

  def accept!(on: Date.current)
    update!(status: "accepted", accepted_on: accepted_on || on)
  end

  # Une nouvelle version : même projet, numéro suivant, lignes recopiées. Le
  # devis d'origine reste tel quel — un devis envoyé ne se réécrit pas. Le titre
  # n'est pas ici : il vit sur le Recording (spine).
  def next_version_attributes
    { version: version + 1, status: "draft", vat_rate: vat_rate,
      valid_until: valid_until, client_comment: client_comment,
      deposit_percent: deposit_percent }
  end

  private

  def total_from_legacy_vat
    return 0 if legacy_total_cents.nil?
    legacy_total_cents - legacy_subtotal_cents.to_i
  end
end
