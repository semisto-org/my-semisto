class ParticipantListsController < ApplicationController
  include VersEcranReact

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
    # v2 (2026-12) : la page d'une FORMATION vit dans l'app React
    # (`/app/academy/sessions/:id`). Le seul rendu v1 qui reste est celui d'un
    # outil Participants posé sur un projet qui n'est pas une formation.
    return vers_ecran_react(@list, nil, garder: %i[collect]) if @activity.academy?

    # Un outil Participants posé sur un projet qui n'est pas une formation : la v2 ne sait plus le poser
    # (`Tool::UNINSTALLABLE_KINDS`, `Project#participant_list_root` ne sert que les sessions Academy). Une liste VIDE
    # n'a rien à montrer ni à perdre : on mène à l'accueil React du projet. Une liste qui porte des inscriptions, des
    # tarifs ou des packs (données d'avant) mène à `/app/projets/:projet/participants/:liste`, l'écran React qui en
    # porte tous les gestes (`donnees` le dit à la table `RedirectionReact`). Restent servis : `?ancienne=1`, la prise
    # d'identité, un cadre Turbo, un gabarit, le projet du Builder et un outil éteint ou masqué par le hub (l'écran
    # React y répondrait 404).
    if !@activity.is_template? && !@activity.builder? && !turbo_frame_request?
      vide = @list.children.active.none?
      if vide || LienV2.page_de_participants(@list)
        # `collect` (le lien « Encaisser » d'une ligne) ne voyage que s'il est un identifiant.
        return if redirige_ecran_du_hub_vers_react(id: @list.id, projet: @activity.id, donnees: (vide ? nil : 1),
                                                   collect: params[:collect].to_s[/\A\d+\z/])
      end
    end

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
  end

  private
end
