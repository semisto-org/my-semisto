module MySemisto
  # Refonte, étape 4b (Michael, 2026-10-16) — LES NOUVELLES DU MOIS sur l'accueil
  # membre. Pas d'outil à part : c'est un message du fil du QG, rangé dans la
  # catégorie « Nouvelles du mois ». Michael l'écrit là où il écrit déjà, avec
  # l'éditeur, les images, les commentaires et la corbeille de tout message
  # (« tout est un Recording »). L'accueil montre la dernière publiée.
  #
  # Portée : les QG des hubs où la personne est membre de l'association. Un
  # brouillon n'est pas un recording : il n'apparaît qu'une fois publié. Un
  # message mis à la corbeille ou archivé disparaît de l'accueil.
  class NouvellesDuMois
    def self.categorie = I18n.t("accueils.membre.nouvelles.categorie")

    def self.pour(member) = new(member).derniere

    def initialize(member)
      @member = member
    end

    # Le recording du message le plus récent, ou nil.
    def derniere = toutes.first

    # Une nouvelle précise (« Lire la suite ») si, et seulement si, la personne
    # peut la lire — nil sinon, que le contrôleur rend en 404.
    def trouver(id) = toutes.find_by(id: id)

    # #376, the hub page: the latest news of ONE hub, under the same rule as
    # `trouver` (so « Lire les nouvelles » never leads to a 404), or nil.
    def latest_for(hub)
      toutes.where(bucket_type: "Project", bucket_id: Project.where(hub_id: hub.id, kind: "hq").select(:id))
            .or(toutes.where(bucket_type: "Library", bucket_id: Library.where(hub_id: hub.id).select(:id)))
            .first
    end

    # La copie par e-mail (Michael, 2026-10-20) : à la publication, la nouvelle
    # part à TOUS les membres du hub — en ordre de cotisation ou non, c'est un
    # choix. Appelée par chaque chemin qui publie ou catégorise un message ;
    # elle ne fait rien pour un message qui n'est pas une nouvelle du mois d'un
    # QG actif. Une seule fois par message : le verrou est posé en SQL avant
    # l'envoi, si bien que deux appels concurrents n'écrivent pas deux fois.
    def self.envoyer!(recording)
      return false unless nouvelle?(recording)

      lock = Message.where(id: recording.recordable_id, members_emailed_at: nil)
                      .update_all(members_emailed_at: Time.current)
      return false if lock.zero?

      NouvelleDuMoisEnvoiJob.perform_later(recording.id)
      true
    end

    # Réservée aux admins (Michael, 2026-11-02) : ranger un message dans
    # « Nouvelles du mois », c'est l'afficher sur l'accueil de TOUS les membres
    # et le leur envoyer par e-mail. Le QG est ouvert à toute l'équipe ; la
    # catégorie, elle, ne l'est qu'aux admins du hub. Ailleurs qu'au QG, le même
    # nom ne publie rien : il n'y a rien à réserver.
    #
    # Depuis le 2026-12-15, les nouvelles s'écrivent dans la section « Discussions »
    # du collectif (la Bibliothèque) ; celles du QG restent lues et envoyées.
    def self.categorie?(category)
      return false if category.nil?

      bucket = category.bucket
      seau_des_nouvelles?(bucket) && category.name.to_s.casecmp?(categorie)
    end

    def self.seau_des_nouvelles?(bucket)
      bucket.is_a?(Library) || (bucket.is_a?(Project) && bucket.kind == "hq")
    end

    def self.publiable_par?(user, hub)
      return false if user.nil? || hub.nil?

      hub.memberships.find_by(user: user)&.admin? || false
    end

    # Vrai quand CETTE personne ne peut pas poser CETTE catégorie.
    def self.reservee_pour?(category, user)
      categorie?(category) && !publiable_par?(user, category.bucket.hub)
    end

    # Les catégories qu'un composeur propose à CETTE personne. `garder` est la
    # catégorie que le message porte déjà : l'auteur qui le corrige la revoit
    # telle quelle plutôt que de la perdre sans le savoir.
    def self.proposees(categories, user, garder: nil)
      categories.reject { |c| c.id != garder&.id && reservee_pour?(c, user) }
    end

    # L'id de « Nouvelles du mois » parmi ces catégories, ou nil (pour le callout).
    def self.categorie_id_dans(categories) = categories.find { |c| categorie?(c) }&.id

    def self.nouvelle?(recording)
      message = recording&.recordable
      return false unless message.is_a?(Message) && recording.status == "active"

      bucket = recording.bucket
      active_bucket = bucket.is_a?(Library) || (bucket.is_a?(Project) && bucket.kind == "hq" && bucket.status == "active")
      # Une nouvelle s'adresse à tous : un message restreint à des groupes n'en est pas une.
      active_bucket && !MessageGroupGrant.exists?(recording_id: recording.id) &&
        message.message_category&.name.to_s.casecmp?(categorie)
    end

    # Les destinataires : les membres du hub, une fois chacun, avec une adresse
    # qui reçoit (un membre anonymisé garde une adresse `.invalid`).
    def self.destinataires(hub)
      Member.where(id: hub.member_enrollments.select(:member_id))
            .where.not(email: [ nil, "" ])
            .where.not("email LIKE ?", "%.invalid")
            .order(:id)
    end

    # Une nouvelle est LONGUE quand l'accueil ne peut pas la montrer entière
    # sans s'alourdir : beaucoup de texte, ou des images et fichiers.
    LONGUEUR_ACCUEIL = 600

    def self.longue?(recording)
      body = recording.recordable.body
      body.to_plain_text.length > LONGUEUR_ACCUEIL || body.body&.attachments&.any?
    end

    private

    def toutes
      return Recording.none if @member.nil?

      hubs = @member.member_enrollments.select(:hub_id)
      qg_ids = Project.where(hub_id: hubs, kind: "hq", status: "active").select(:id)
      Recording.active
               .where(bucket_type: "Project", bucket_id: qg_ids)
               .or(Recording.active.where(bucket_type: "Library", bucket_id: Library.where(hub_id: hubs).select(:id))
                            .where.not(id: MessageGroupGrant.select(:recording_id)))
               .where(recordable_type: "Message")
               .joins("JOIN messages m ON m.id = recordings.recordable_id")
               .joins("JOIN message_categories mc ON mc.id = m.message_category_id")
               .where("LOWER(mc.name) = LOWER(?)", self.class.categorie)
               .order(created_at: :desc, id: :desc)
               .preload(:recordable, :creator)
    end
  end
end
