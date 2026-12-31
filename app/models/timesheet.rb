class Timesheet < ApplicationRecord
  include Recordable

  belongs_to :user

  # #749 — les kilomètres du déplacement de CETTE prestation. Ils se saisissent
  # ici et nulle part ailleurs : la note de frais manuelle a disparu (décision
  # Michael du 2026-08-19, « timesheet seulement »).
  #
  # `mileage_claim` est le verrou anti-double-remboursement : une ligne liée à
  # une note n'est plus jamais ramassée. Il vaut `nil` tant que le job mensuel
  # n'est pas passé.
  belongs_to :mileage_claim, optional: true

  # ISC-1448 — LA RÉUNION DONT CETTE LIGNE EST SORTIE, quand elle est sortie
  # d'une réunion (pointage collectif depuis la page, #1140). Nil pour le
  # tiroir et l'import. C'est ce qui permet de ROUVRIR le lot pour le corriger
  # (ISC-1449) sans deviner par (projet, jour, note) — la note peut avoir
  # changé, et une même journée peut porter deux réunions. En base, la clé
  # étrangère met à NULL si la réunion disparaît : la ligne, elle, reste.
  belongs_to :schedule_entry, optional: true

  # #1139 — LA NOTE RESTE UNE NOTE. Le tiroir de pointage laisse écrire une
  # mention courte sur la ligne (« Semisto Day », demande Michael du 2026-09-06) ;
  # ce n'est pas là qu'on rédige un compte rendu — celui-là est un Document du
  # projet, avec son corps riche, ses commentaires et sa recherche.
  #
  # 140, et le nombre n'est écrit QU'ICI : le `maxlength` du champ le lit
  # (`Timesheet::NOTE_MAX`), si bien que la borne du navigateur et celle du
  # serveur ne peuvent pas diverger.
  NOTE_MAX = 140

  validates :worked_on, presence: true
  validates :hours, numericality: { greater_than: 0 }
  validates :kilometers, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  # `on: :create` SEULEMENT, et c'est une décision, pas une commodité : l'import
  # legacy a posé des descriptions bien plus longues que 140 caractères (la
  # phrase « [Membre legacy non rattaché : … ] » que `legacy:trash_timesheets`
  # cherche encore en est une). Valider à l'édition rendrait ces lignes-là
  # INVALIDES — corriger deux heures mal pointées échouerait sur un texte qu'on
  # n'a pas écrit et qu'on ne veut pas tronquer dans le dos de son auteur.
  validates :description, length: { maximum: NOTE_MAX }, allow_blank: true, on: :create

  # ISC-1235 (#1242) — UNE HEURE SEMOS N'EST JAMAIS « HORS FORFAIT ».
  #
  # Le hors-forfait qualifie une heure FACTURABLE qui dépasse ce que le client a
  # acheté ; appliqué à du Semos, il ne veut rien dire — il n'y a pas de forfait
  # à dépasser sur du temps qui n'est pas vendu. L'invariant vit ici pour que le
  # refus porte sa phrase (API en 422, formulaire sous le champ), et EN BASE
  # (`timesheets_beyond_package_requires_billable`) pour qu'aucun chemin ne le
  # contourne.
  #
  # Ce qui ne vit PAS ici : la remise à faux automatique. Les trois formulaires
  # la font en amont (la case se décoche avec le segment, et le contrôleur ne
  # lit la case que si « Facturable » est retenu) ; la faire ici transformerait
  # silencieusement une écriture d'API contradictoire en écriture valide — or
  # deviner l'intention d'un client qui se contredit, c'est écrire à sa place.
  validate :hors_forfait_suppose_facturable


  # #1140 — LE titre du recording qui porte cette ligne, calculé à UN endroit.
  # Il était recopié à quatre : la création du tiroir (qui interpolait la chaîne
  # brute du formulaire), sa mise à jour (qui interpolait la décimale relue), et
  # deux importeurs legacy. Les deux premiers divergeaient déjà — « 2 h » d'un
  # côté, « 2.0 h » de l'autre pour la même saisie. Un seul calcul, un seul
  # registre : le pointage collectif d'une réunion écrit exactement comme le
  # tiroir écrit.
  def recording_title = "#{user.display_name} · #{hours} h"

  # #1140 — LE chemin d'écriture d'une ligne d'heures, pour TOUS les appelants.
  # Il vivait dans `TimesheetsController#create` : le tiroir de la My Bar
  # composait, et tout autre appelant — le pointage collectif d'une réunion,
  # demain un import — aurait recopié la même incantation. Deux recopies, deux
  # titres qui divergent au premier changement (c'est déjà arrivé, voir ci-dessus).
  #
  # `sheet` arrive DÉJÀ construit et non validé : l'appelant en a besoin pour
  # repeupler son formulaire quand une garde refuse, et `Recording.compose!`
  # valide de toute façon avant d'écrire quoi que ce soit.
  def self.compose_for!(project:, creator:, sheet:)
    Recording.compose!(bucket: project, creator: creator, recordable: sheet,
                       title: sheet.recording_title)
  end

  # Parité interface ↔ API — CE QUI INTERDIT DE POINTER sur un projet, dit une
  # fois. Les deux refus vivaient dans `TimesheetsController#create` ; l'API
  # (`POST /api/v1/timesheets`) les lit ici. nil = autorisé.
  #   :disabled — #112, le suivi du temps n'est pas allumé sur ce projet ;
  #   :archived — un projet rangé (ou jeté) ne se pointe plus.
  def self.refus_de_pointage(project)
    return :disabled unless project.time_tracking_enabled?
    return :archived unless project.status == "active"

    nil
  end

  # #770 — CORRIGER une ligne, par l'écran comme par l'API. Rend le booléen
  # d'`update` (le refus se dit à l'appelant).
  #
  # #749 — le verrou anti-double-remboursement : une ligne déjà ramassée par une
  # note de frais ne laisse plus toucher ses kilomètres. La valeur soumise est
  # IGNORÉE plutôt que refusée — l'écran a déjà désactivé le champ, et une
  # requête forgée ne doit pas pouvoir rouvrir le remboursement.
  #
  # Le titre du recording porte les heures : il mentirait après une correction.
  def corriger(attributes)
    attributes = attributes.to_h.symbolize_keys
    attributes.delete(:kilometers) if mileage_claim_id?
    return false unless update(attributes)

    recording&.update(title: recording_title)
    true
  end

  # Les lignes que le remboursement mensuel doit ramasser : des kilomètres, et
  # pas encore de note. Le caractère FACTURABLE n'entre pas en compte — rembourser
  # un trajet n'a rien à voir avec la facturation d'un client (cadrage #749).
  scope :reimbursable, -> { where(mileage_claim_id: nil).where(kilometers: 1..) }

  # QUI PEUT METTRE CETTE LIGNE À LA CORBEILLE. La corbeille de la spine laissait
  # passer n'importe quel membre qui VOYAIT la ligne : la règle n'existait que
  # dans l'écran d'édition (`mine!`), c'est-à-dire nulle part pour un PATCH
  # direct ou un jeton d'API. Elle vit ici, lue par les deux portes
  # (`recordings#trash`, `DELETE /api/v1/recordings/:id`) et par les vues qui
  # décident d'afficher le bouton — un seul droit, trois lecteurs.
  #
  # - Une ligne déjà reprise dans une note de frais ne part PLUS : la note garde
  #   ses kilomètres et son trajet, et la ligne qui les justifie disparaîtrait
  #   du Reporting. Même verrou que les kilomètres à l'édition (#749).
  # - Le pointeur, et l'admin du hub — qui fait le ménage aujourd'hui (import
  #   legacy, ré-attributions) et ne doit pas le perdre en route.
  def trashable_by?(user)
    return false if user.blank? || mileage_claim_id?
    return true if user_id == user.id

    hub = recording&.bucket&.hub
    hub.present? && hub.memberships.find_by(user: user)&.admin? || false
  end

  # ── DÉPLACER une ligne vers un autre projet (ménage, demande Michael 2026-10-23)
  #
  # Pourquoi `Recording#move_to_project!` refusait (`not_movable`) : une ligne
  # d'heures est composée SANS parent (`compose_for!`), elle n'appartient à
  # aucun outil — or le déplacement de la spine atterrit « dans le même outil
  # du projet cible ». Il n'y a pas d'outil à viser : déplacer une ligne, c'est
  # changer son bucket (elle et ses commentaires), rien d'autre. Le geste vit
  # ici plutôt que d'élargir `movable?`, qui dit « a une place dans un outil ».
  #
  # Les gardes, et pourquoi chacune est légitime :
  #   :admins_only          — réservé aux admins du hub, ceux qui font le ménage
  #                           (même droit que la corbeille des lignes des autres) ;
  #   :mileage_claim_locked — une ligne reprise dans une note de frais a VENTILÉ
  #                           ses kilomètres sur SON projet (`allocate_by_kilometers!`) :
  #                           la déplacer laisserait la dépense sur l'ancien projet
  #                           sans que personne le voie. On corrige d'abord la
  #                           ventilation de la note, ou on la retire ;
  #   :time_tracking_disabled — sur un projet sans suivi du temps, la ligne ne
  #                           s'afficherait dans aucun Reporting : du temps perdu ;
  #   :other_hub            — l'isolation entre hubs ;
  #   :read_only_project    — un projet qu'on ne fait que lire (ISC-1072).
  # Un projet ARCHIVÉ reste une destination admise : le ménage porte justement
  # sur de l'historique.
  #
  # Une ligne sortie d'une réunion (`schedule_entry`) s'en détache : elle n'est
  # plus une heure de CE lot, et la laisser rattachée la ferait réapparaître
  # dans la correction du lot (ISC-1449) sous un projet qui n'est plus le sien.
  class DeplacementRefuse < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super(code.to_s)
    end
  end

  def refus_de_deplacement(project, par:)
    hub = recording&.bucket&.hub
    return :admins_only unless hub.present? && par.present? && hub.memberships.find_by(user: par)&.admin?
    return :other_hub unless project.hub_id == hub.id
    return :read_only_project unless project.writable_by?(par)
    return :mileage_claim_locked if mileage_claim_id?
    return :time_tracking_disabled unless project.time_tracking_enabled?

    nil
  end

  def deplacer_vers!(project, par:)
    refusal = refus_de_deplacement(project, par: par)
    raise DeplacementRefuse, refusal if refusal

    departure = recording.bucket
    return recording if departure.id == project.id

    transaction do
      recording.reassign_bucket_to!(project)
      update!(schedule_entry: nil) if schedule_entry_id?
      recording.reload.record_event!(actor: par, action: "moved",
                                     details: { from_project_id: departure.id, from_project: departure.name,
                                                to_project_id: project.id, to_project: project.name })
    end
    recording
  end

  private

  def hors_forfait_suppose_facturable
    errors.add(:beyond_package, :requires_billable) if beyond_package? && !billable?
  end
end
