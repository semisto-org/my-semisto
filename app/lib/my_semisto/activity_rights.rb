module MySemisto
  # ISC-267 — droits d'un membre SUR UNE activité (Project kind: academy), résolus
  # LIVE au niveau modèle (jamais figés dans un jeton — doctrine plan §2). Quatre
  # niveaux, exactement comme le legacy :
  #
  #   1. INSCRIT (`registered?`)  — le membre a une PARTICIPATION dans l'activité
  #      (Participant lié par `contacts.member_id` OU par email). Lecture + (à venir)
  #      feedback/covoiturage.
  #   2. FORMATEUR (`granted?`) — le membre est FORMATEUR de l'activité : un de ses
  #      CONTACTS figure parmi les animateurs (`Project#facilitator_ids`, des contacts
  #      depuis 2026-10-07). Lecture + upload (§3).
  #   3. ACCÈS MY SEMISTO ACCORDÉ (`access_granted?`) — un des CONTACTS du membre figure
  #      dans `Project#access_contact_ids` (mandat Michael 2026-07-10, remise en place du
  #      legacy `academy_trainings.access_contact_ids`). L'accédant voit la fiche « comme
  #      si on était participant » : LECTURE (docs visibles), PAS d'upload — sauf s'il est
  #      AUSSI formateur (auquel cas granted? tranche l'upload). Ce sont l'organisateur, le
  #      formateur non inscrit… à qui on ouvrait déjà l'accès portail dans l'ancienne app.
  #   4. UPLOAD (`can_upload?`) — FORMATEUR ET NON inscrit (règle « formateur »). Un inscrit
  #      qui est AUSSI formateur n'a PAS le droit d'upload (AC-2) ; un simple accédant non
  #      plus (il n'est pas granted?).
  #
  # La lecture de la fiche est ouverte à `can_read?` (inscrit OU formateur OU accès accordé).
  # Les erreurs d'accès en écriture se traduisent en 404 opaque au contrôleur (jamais 403).
  class ActivityRights
    def self.for(member, activity) = new(member, activity)

    def initialize(member, activity)
      @member = member
      @activity = activity
    end

    def registered?
      return false if @member.nil? || @activity.nil?
      return @registered if defined?(@registered)

      @registered =
        if member_contact_ids.empty?
          false
        else
          participant_ids = Participant.where(contact_id: member_contact_ids).select(:id)
          Recording.active
                   .where(recordable_type: "Participant", recordable_id: participant_ids, bucket_id: @activity.id)
                   .exists?
        end
    end

    # Formateur de l'activité : un des contacts du membre anime l'activité ou une
    # de ses séances (`TrainerActivities`, la définition unique).
    def granted?
      return false if @member.nil? || @activity.nil?
      return @granted if defined?(@granted)

      @granted = (@activity.facilitator_ids & member_contact_ids).any? ||
                 MySemisto::TrainerActivities.for(@member).include?(@activity)
    end

    # Accès My Semisto accordé (parité legacy `access_contact_ids`) : un des CONTACTS du
    # membre figure dans `access_contact_ids`. Ouvre la LECTURE « comme si on était
    # participant » (docs visibles), sans upload — l'upload reste réservé aux formateurs.
    def access_granted?
      return false if @member.nil? || @activity.nil?
      return @access_granted if defined?(@access_granted)

      granted_ids = @activity.access_contact_ids
      @access_granted =
        if granted_ids.empty? || member_contact_ids.empty?
          false
        else
          (granted_ids & member_contact_ids).any?
        end
    end

    # Droit d'upload/suppression de documents + édition album : FORMATEUR ET non inscrit.
    # Un simple accédant (access_granted? sans granted?) n'y a jamais droit.
    def can_upload?
      granted? && !registered?
    end

    # 2026-10-28 (Michael) — formateur SEULEMENT (ni inscrit, ni accès accordé) :
    # son activité vit dans l'Espace formateur, pas dans « Mes formations ».
    def trainer_only?
      granted? && !registered? && !access_granted?
    end

    # La fiche est lisible par un inscrit, un formateur OU un accédant My Semisto.
    def can_read?
      registered? || granted? || access_granted?
    end

    # Le User qui signe les documents déposés (la spine exige un User créateur) :
    # le compte du formateur s'il en a un, sinon le créateur de l'activité — même
    # repli que les retours des participants (FeedbackSubmission). `uploaded_by:
    # "trainer"` dit, lui, que c'est le formateur qui a déposé. nil si non formateur.
    def uploader_user
      return @uploader_user if defined?(@uploader_user)
      @uploader_user =
        if granted?
          User.find_by(member_id: @member.id) || @activity.creator
        end
    end

    private

    # Contacts du membre, tous hubs confondus : lien CRM explicite OU même email.
    def member_contact_ids
      @member_contact_ids ||= Contact
        .where("contacts.member_id = :id OR LOWER(contacts.email) = :email",
               id: @member.id, email: @member.email.to_s.downcase)
        .pluck(:id)
    end
  end
end
