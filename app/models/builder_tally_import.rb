# ISC-1145 (#1182) — L'HISTORIQUE TALLY REJOINT LE TABLEAU.
#
# Vingt-deux retours donnés entre le 2026-08-27 et le 2026-09-09 par trois
# personnes. Les laisser dans un export JSON reviendrait à dire à ces trois
# personnes que ce qu'elles ont pris le temps d'écrire ne comptait pas — et à
# ouvrir le Builder sur un tableau vide alors que la moitié du travail de
# départ est déjà là.
#
# TROIS PROPRIÉTÉS, et chacune vaut une règle :
#
# 1. IDEMPOTENT. La clé est `tally_submission_id`, avec un index unique partiel
#    en base (posé par B1) : ce n'est pas une précaution de code, c'est la
#    contrainte qui tient si l'on lance la commande deux fois dans le conteneur
#    de production, ce qui arrivera.
#
# 2. IL N'INVENTE PAS D'AUTEUR. On cherche par `user_id` — mais seulement si
#    l'e-mail concorde : un identifiant d'export pointe une base qui a pu bouger,
#    et attribuer le retour de quelqu'un à quelqu'un d'autre est pire que ne pas
#    l'importer. À défaut, par e-mail, insensible à la casse. À défaut encore, la
#    ligne est SAUTÉE et NOMMÉE dans le résumé — jamais rattachée au hasard, et
#    jamais avalée en silence.
#
# 3. IL EST SILENCIEUX. Aucune notification, aucun job Nova, aucun événement
#    daté d'aujourd'hui : un import qui réveille quarante boîtes le lendemain
#    matin pour des retours vieux de deux semaines est un import raté.
#    Mécaniquement, trois choses le garantissent — `Current.user` reste NUL
#    (toutes nos politiques d'acteur se taisent sans acteur, cf.
#    `ProjectWriteGuarded` et `BodyMentions`), l'attribut `importing`
#    court-circuite la synchro de références, et les horodatages du `Recording`,
#    du recordable et de l'événement sont RÉÉCRITS à la date de soumission.
class BuilderTallyImport
  CHEMIN_PAR_DEFAUT = "db/data/tally_feedback_ODMeYY.json".freeze

  # Les trois questions du formulaire ODMeYY, telles qu'elles étaient posées.
  # « Une idée » n'existait pas chez Tally : le type `idea` n'apparaîtra donc
  # que sur les demandes nées dans Terranova.
  KINDS = {
    "Un bug à corriger" => "bug",
    "Une amélioration souhaitée" => "need",
    "Une question" => "question"
  }.freeze

  TITRE_MAX = 80

  Rapport = Struct.new(:creees, :sautees, :deja, keyword_init: true) do
    def lignes
      [
        I18n.t("builder.import.summary.created", count: creees.size),
        I18n.t("builder.import.summary.already", count: deja.size),
        I18n.t("builder.import.summary.skipped", count: sautees.size)
      ] + sautees.map { |motif| "  - #{motif}" }
    end
  end

  def initialize(path: nil)
    @path = Rails.root.join(path.presence || CHEMIN_PAR_DEFAUT)
  end

  def call
    rapport = Rapport.new(creees: [], sautees: [], deja: [])
    soumissions.each { |soumission| importer(soumission, rapport) }
    rapport
  end

  private

  attr_reader :path

  def soumissions
    donnees = JSON.parse(File.read(path))
    # L'export porte un en-tête (`source`) au-dessus de ses soumissions ; on
    # accepte aussi un tableau nu, qui est la forme qu'aura n'importe quel
    # extrait fabriqué à la main pour rejouer une ligne.
    donnees.is_a?(Array) ? donnees : Array(donnees["submissions"])
  end

  def importer(soumission, rapport)
    identifiant = soumission["id"].to_s
    if identifiant.blank?
      rapport.sautees << I18n.t("builder.import.skipped.no_id")
      return
    end
    if BuilderRequest.exists?(tally_submission_id: identifiant)
      rapport.deja << identifiant
      return
    end

    auteur = auteur_de(soumission)
    if auteur.nil?
      rapport.sautees << I18n.t("builder.import.skipped.unknown_author",
                                id: identifiant, email: soumission["email"].presence || "–")
      return
    end

    rapport.creees << creer!(soumission, auteur, identifiant)
  end

  # `user_id` D'ABORD, mais seulement si l'e-mail concorde (cf. règle 2).
  def auteur_de(soumission)
    email = soumission["email"].to_s.strip
    par_id = User.find_by(id: soumission["user_id"])
    return par_id if par_id && email.present? && par_id.email_address.to_s.casecmp?(email)
    return nil if email.blank?

    User.where("LOWER(email_address) = ?", email.downcase).first
  end

  def creer!(soumission, auteur, identifiant)
    depose_le = Time.zone.parse(soumission["submitted_at"].to_s) || Time.current
    chemin = soumission["page"].to_s
    route = route_de(chemin)

    demande = BuilderRequest.new(
      kind: KINDS.fetch(soumission["tally_kind"].to_s, "need"),
      tally_submission_id: identifiant,
      page_url: chemin.presence,
      route: route,
      screen: (BuilderScreen.label(route) if route),
      origin_hub: Hub.find_by(name: soumission["hub"].to_s)
    )
    demande.importing = true

    recording = Recording.compose!(bucket: Project.builder, creator: auteur, recordable: demande,
                                   title: titre_de(soumission, depose_le))
    demande.update!(body: corps_de(soumission))
    # L'auteur SUIT sa demande, comme s'il venait de la déposer : c'est ce qui
    # lui vaudra d'apprendre, en B4, que son retour de fin août a avancé. Un
    # abonnement ne prévient personne au moment où on le pose.
    recording.subscribe!(auteur)

    evenement = recording.record_event!(actor: auteur, action: "created")
    # Les horodatages sont RÉÉCRITS après coup plutôt que posés à la création :
    # `created_at` est géré par Rails, et une demande dont l'activité daterait
    # d'aujourd'hui apparaîtrait en tête du fil de tout le monde demain matin.
    dater!(recording, depose_le)
    dater!(demande, depose_le)
    dater!(evenement, depose_le)
    identifiant
  end

  # La route de l'écran d'où partait le retour, déduite du CHEMIN de l'URL
  # archivée. Nil dès que la reconnaissance échoue — un export de deux semaines
  # peut pointer un écran qui n'existe plus, et ce n'est pas une raison de
  # perdre le retour : le corps dit toujours ce qui n'allait pas.
  def route_de(url)
    return nil if url.blank?

    BuilderScreen.route_for_path(URI.parse(url).path)
  rescue URI::InvalidURIError
    nil
  end

  def dater!(enregistrement, moment)
    enregistrement.update_columns(created_at: moment, updated_at: moment)
  end

  # Le titre est la PREMIÈRE LIGNE du retour, coupée au mot. Tally ne demandait
  # pas de titre ; les gens ont écrit un paragraphe, dont la première phrase dit
  # presque toujours de quoi il s'agit — c'est elle qu'on lira dans la liste.
  def titre_de(soumission, depose_le)
    premiere = soumission["body"].to_s.split("\n").map(&:strip).find(&:present?)
    coupe = premiere&.truncate(TITRE_MAX, separator: " ")
    coupe.presence || I18n.t("builder.import.fallback_title", date: I18n.l(depose_le.to_date, format: :long))
  end

  # Le corps est du TEXTE BRUT : chaque ligne non vide devient un paragraphe, et
  # tout est échappé. Un retour qui contenait « <3 » ou « a < b » ne doit pas
  # partir en balise ouverte dans un champ riche.
  def corps_de(soumission)
    paragraphes = soumission["body"].to_s.split(/\n+/).map(&:strip).select(&:present?)
                                    .map { |ligne| "<p>#{ERB::Util.html_escape(ligne)}</p>" }
    if soumission["had_attachment"]
      # La capture n'a pas suivi l'export (Tally ne la sort pas avec les
      # soumissions). On le DIT plutôt que de laisser croire que la personne
      # n'en avait pas joint — c'est la différence entre un trou connu et un
      # trou silencieux.
      paragraphes << "<p><em>#{ERB::Util.html_escape(I18n.t("builder.import.had_attachment"))}</em></p>"
    end
    paragraphes.join
  end
end
