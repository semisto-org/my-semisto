class ParticipantListsController < ApplicationController
  before_action :require_hub

  # LA PAGE DE L'OUTIL « FORMATION » (ISC-837). Depuis l'epic #1013 elle porte
  # tout ce que la fiche Academio portait : le vivant sur la page (note du
  # coordinateur, inscriptions, participants et paiements, séances, packs), et
  # l'administratif dans « Réglages de la formation » (TrainingsController#edit).
  #
  # L'accès est celui de la spine — `visible_recording!` : appartenance au projet,
  # isolation de hub, aucun `InterfaceGrant` (ISC-838).
  def show
    @list = visible_recording!("ParticipantList", params[:id])
    @activity = @list.bucket
    @categories = @list.children.where(recordable_type: "ParticipantCategory").active.order(:created_at)

    recs = @list.children.where(recordable_type: "Participant").active
                .includes(recordable: [ :contact, :participant_category, :payments, :promo_code,
                                        { companion_of_participant: :contact },
                                        { payment_plan: { payment_installments: :payment }, registration_packs: :training_pack } ])
                .order(:created_at)
    # Passe coordinatrice 2026-08-29 — l'écran répond d'abord aux questions du
    # quotidien : qui vient, qui a payé, qui relancer. Les groupes suivent les
    # statuts (le vivant, la file d'attente, les annulées repliées) et le bandeau
    # agrège l'argent — calculé ICI, pas dans la vue.
    grouped = recs.group_by { |r| r.recordable.status }
    @active_recs    = (grouped["confirmed"] || []) + (grouped["registered"] || [])
    @waitlist_recs  = grouped["waitlist"] || []
    @cancelled_recs = grouped["cancelled"] || []
    # 2026-10-21 — les inscriptions sans acompte depuis un mois sortent du vivant
    # pour une section « À traiter ». Elles restent comptées partout ailleurs
    # (argent attendu, statuts) : seul l'écran les range à part.
    @stale_recs = @active_recs.select { |r| r.recordable.stale_deposit? }

    countable = @active_recs.map(&:recordable)
    @expected_cents = countable.sum(&:expected_cents)
    @paid_cents     = countable.sum(&:paid_cents)
    # #1076 — le reste se compte en DEUX populations, pas une. « N inscriptions
    # n'ont pas soldé » mêlait l'acompte reçu et le rien reçu ; l'écran doit dire
    # qui a fait sa part. Un·e accompagnant·e (dû = 0) ne tombe dans aucune des deux.
    outstanding = countable.select { |pa| pa.expected_cents > pa.paid_cents }
    @outstanding_count = outstanding.size
    @partial_count = outstanding.count { |pa| pa.paid_cents.positive? }
    @unpaid_count  = @outstanding_count - @partial_count
    @confirmed_count   = grouped.fetch("confirmed", []).size
    @registered_count  = grouped.fetch("registered", []).size
    # #1077 — LES PLACES PRISES, définition partagée : une place n'est prise que
    # lorsque l'acompte est reçu. Les inscriptions sans acompte se comptent à côté —
    # elles appellent une relance, pas un oubli. Compté sur les participants DÉJÀ
    # chargés : les recompter en base sur le même écran serait absurde.
    @seats = Academio::SeatCounts.from(countable)

    # Tous statuts confondus, dans l'ordre d'inscription : les packs se vendent
    # aussi à une personne en liste d'attente, et le compteur d'emails porte sur
    # toute la liste. ISC-841 a emporté la matrice de présences qui se servait
    # aussi d'ici — elle vit maintenant sur sa propre sous-page, avec ses propres
    # requêtes.
    @participants = recs

    # Le tarif ne se lit sur la ligne que s'il distingue quelqu'un : neuf fois
    # « Participation à la semaine Focus » n'apprend rien à personne.
    @show_category = recs.map { |r| r.recordable.participant_category_id }.compact.uniq.size > 1

    load_training_sections if @activity.academy?
    # Refonte, étape 6 — l'en-tête partagé de la session (état, jauges, onglets).
    @header = Academio::SessionHeader.new(@list) if @activity.academy?
  end

  private

  # Les sections absorbées de la fiche Academio (ISC-837). Elles n'ont de sens que
  # sur un projet `kind: academy` : un outil Participants posé sur un cercle garde
  # exactement l'écran qu'il avait.
  #
  # Refonte, étape 6 — les séances et la note sont passées dans l'onglet
  # « Aperçu », et les chiffres des portes (bilan, documents, e-mails, réponses)
  # dans l'en-tête partagé (`Academio::SessionHeader`) : il ne reste ici que ce
  # que l'onglet « Inscrit·es » affiche.
  def load_training_sections
    # Inscription publique : cette liste héberge le formulaire ; son jeton est
    # généré à la demande, quand les inscriptions sont ouvertes.
    @registration_list = @list.recordable
    @registration_list.ensure_registration_token! if @activity.registration_mode == "open"

    # PACKS d'inscription — un lot de tarifs de CETTE formation vendu à prix groupé.
    @packs = @list.children.where(recordable_type: "TrainingPack").active.includes(:recordable).order(:created_at).to_a
  end
end
