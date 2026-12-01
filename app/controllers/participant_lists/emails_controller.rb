module ParticipantLists
  # LA SOUS-PAGE « EMAILS » DE L'OUTIL FORMATION (#1018, ISC-856/857).
  #
  # Terranova envoie cinq emails à une inscrite — la confirmation, le rappel de
  # séance, la relance de solde, la demande de retour, le lien de paiement — et
  # jusqu'ici AUCUN écran ne les montrait. Quand quelqu'un dit « je n'ai rien
  # reçu », le coordinateur n'avait ni la trace de ce qui était parti, ni le
  # moyen de renvoyer : il fallait ouvrir la console de production.
  #
  # L'écran répond à trois questions, dans cet ordre :
  #   1. QU'EST-CE QUI EST PARTI ? — le journal, du plus récent au plus ancien.
  #   2. QUI A REÇU QUOI ? — la matrice participant × type, d'un coup d'œil.
  #   3. QU'EST-CE QUI VA PARTIR ? — les dates J-7 / J+1 des séances à venir,
  #      calculées par la RÈGLE DU JOB (`AcademyLifecycleEmailsJob`), jamais par
  #      une seconde règle recopiée ici.
  #
  # Règle Michael du 2026-09-01 (epic #1013) : ce qu'un coordinateur doit voir
  # dans sa fonction se lit depuis l'outil, PAR APPARTENANCE AU PROJET, sans
  # grant de lentille. La garde est celle de la spine — `visible_recording!`.
  #
  # LECTURE PURE. Les gestes qui envoient vivent ailleurs, en POST : sur
  # l'inscription (`ParticipantsController#resend_confirmation`), et depuis
  # 2026-10-24 les emails écrits aux participant·es (`MessagesController`) et
  # leur rattrapage (`CatchUpsController`), que cette page liste en tête.
  class EmailsController < ApplicationController
    before_action :require_hub

    def index
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      # Les emails du cycle de vie n'existent que pour une FORMATION : un outil
      # `participant_list` posé sur un cercle n'en envoie aucun.
      raise ActiveRecord::RecordNotFound unless @activity.academy?

      @type = @activity.training_type
      # LES PARTICIPANTS VISIBLES DE CETTE ACTIVITÉ, et eux seuls. Le journal se
      # résout par eux — jamais par un id d'`AcademyEmailDelivery` porté par la
      # requête : c'est ce qui rend l'isolation de hub structurelle plutôt que
      # vérifiée après coup.
      @participant_recs = @list.children.where(recordable_type: "Participant").active
                               .includes(recordable: :contact).order(:created_at).to_a
      @recording_by_participant_id = @participant_recs.index_by(&:recordable_id)

      load_messages
      load_journal
      load_matrix
      load_upcoming
    end

    private

    # ── LES EMAILS ÉCRITS (2026-10-24) ────────────────────────────────────────
    # Ceux que la coordination a écrits aux participant·es (`TrainingMessage`),
    # et le RATTRAPAGE : qui, inscrit après, n'en a pas reçu un.
    def load_messages
      @messages = @activity.training_messages.recent_first.includes(:author, :recipients).to_a
      @missed = Academio::TrainingMessages.missed_by(@activity)
      @recording_by_participant = @participant_recs.index_by(&:recordable_id)
      @can_write = !lecture_seule?(@list)
    end

    # ── LE JOURNAL ────────────────────────────────────────────────────────────
    # Les filtres se valident : le type contre la liste fermée, le participant
    # dans les participants de CETTE activité. Une valeur inconnue ne filtre rien
    # plutôt que de vider l'écran sans dire pourquoi.
    def load_journal
      @kind_filter = params[:kind].presence_in(AcademyEmailDelivery::KINDS)
      @participant_filter = @participant_recs.find { |rec| rec.id.to_s == params[:participant].to_s }

      scope = deliveries_scope.includes(:schedule_entry, participant: :contact)
      @total_count = scope.count
      scope = scope.where(kind: @kind_filter) if @kind_filter
      scope = scope.where(participant_id: @participant_filter.recordable_id) if @participant_filter
      @deliveries = scope.recent_first.to_a
    end

    # ── LA MATRICE « QUI A REÇU QUOI » ────────────────────────────────────────
    # Le DERNIER envoi par (participant, type) : c'est la date qu'on cherche
    # quand on survole une case. Construite sur le journal COMPLET, jamais sur le
    # journal filtré — une matrice qui suivrait le filtre mentirait sur ce que la
    # personne a reçu.
    def load_matrix
      @matrix = {}
      deliveries_scope.order(:sent_at).pluck(:participant_id, :kind, :sent_at)
                      .each { |pid, kind, sent_at| @matrix[[ pid, kind ]] = sent_at }
    end

    # ── CE QUI VA PARTIR ──────────────────────────────────────────────────────
    def load_upcoming
      @upcoming_sessions = upcoming_sessions
      # L'état des réglages du type, lu par la MÊME règle que celle qui décide de
      # l'envoi. Sans type d'activité, tout est activé (opt-out).
      #
      # Sur les QUATRE emails que le type gouverne, et pas les cinq du journal :
      # le lien de paiement n'a pas de réglage — il ne part QUE d'un geste, et
      # l'afficher ici laisserait croire qu'on peut l'éteindre.
      @email_settings = TrainingType::EMAIL_KINDS.index_with do |kind|
        AcademyLifecycleEmailsJob.type_allows?(@type, kind)
      end
      # 2026-10-28 — le rappel J-7 se tait quand le workflow lancé de la
      # session porte les infos pratiques (Academio::LifecycleEmails).
      @reminder_replaced = Academio::LifecycleEmails.reminder_replaced?(@activity)
      @email_settings["reminder"] = false if @reminder_replaced
      # Le lien vers le type n'existe que pour qui peut l'ouvrir : jamais un lien
      # mort, jamais un 403 (même règle que le Bilan et l'Administratif).
      @can_open_type = Current.user&.granted?("academio")
    end

    def deliveries_scope
      AcademyEmailDelivery.where(participant_id: @recording_by_participant_id.keys)
    end

    # Les séances À VENIR de l'activité, en ordre chronologique. « À venir » se
    # compte sur la FIN de séance : un week-end commencé hier et qui finit demain
    # a encore sa demande de retour devant lui.
    def upcoming_sessions
      visible_recordings.active
                        .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id)
                        .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                        .where("COALESCE(se.ends_at, se.starts_at) >= ?", Time.current.beginning_of_day)
                        .order(Arel.sql("se.starts_at ASC"))
                        .preload(:recordable)
                        .to_a
    end
  end
end
