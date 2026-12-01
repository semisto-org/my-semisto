module MySemisto
  # ISC-267/268 — dépôt de documents de formation par un FORMATEUR depuis le portail.
  # Orchestration (les droits sont vérifiés en amont par le contrôleur — 404 opaque
  # si non autorisé). Un dépôt = un lot de fichiers pour UNE cible (« Général » OU
  # une session).
  #
  # #1015 — LES RÈGLES DU DÉPÔT NE VIVENT PLUS ICI. Elles ont été extraites dans
  # `TrainingDocumentDeposit`, partagé avec la sous-page « Documents » de l'outil
  # Formation : au moins un fichier, ≤ 200 Mo, session de CETTE activité, nom par
  # défaut = nom du fichier, composition dans la spine, un job de compression par
  # PDF. Une seule implémentation du geste, sinon les deux portes divergent.
  #
  # Ce qui reste propre au PORTAIL, et la raison de cette sous-classe :
  #   - `uploaded_by: "trainer"` — c'est un formateur qui pose, pas l'équipe ;
  #   - EXACTEMENT 1 notification Slack par lot, qui NOMME le membre déposant et
  #     pointe l'URL du portail : elle prévient l'équipe qu'un extérieur a posé
  #     quelque chose. Un dépôt interne n'a personne à prévenir ;
  #   - le registre de langue des messages d'erreur (parité legacy, vouvoyé).
  class DocumentDeposit < ::TrainingDocumentDeposit
    # `uploader` : le User animateur (créateur des recordings ; le sujet portail est
    # un Member, mais la spine exige un User créateur — c'est le formateur).
    def initialize(activity:, member:, uploader:, files:, session_id: nil, name: nil)
      @member = member
      super(activity: activity, uploader: uploader, files: files, session_id: session_id, name: name)
    end

    private

    def uploaded_by = "trainer"

    def message_scope = "my_semisto.academy.documents"

    def enqueue_effects(documents, session)
      # EXACTEMENT une notif Slack par dépôt (multi-fichiers = un seul message).
      SlackNotificationJob.perform_later(slack_text(documents.size, session))
      super
    end

    def slack_text(count, session)
      I18n.t("my_semisto.academy.slack.deposit",
             member: @member.name.presence || @member.email,
             count: I18n.t("my_semisto.academy.documents.count_full", count: count),
             activity: @activity.name,
             session: session_label(session),
             url: MySemisto::Routing.activity_url(@activity.id))
    end

    def session_label(session)
      return msg(:general_label) if session.nil?

      session.starts_at&.strftime("%d/%m") ||
        session.recording&.title.presence ||
        msg(:general_label)
    end
  end
end
