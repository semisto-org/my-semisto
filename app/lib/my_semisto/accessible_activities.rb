module MySemisto
  # ISC-280/283 — les activités Semisto Academy accessibles à un membre, TOUS HUBS
  # confondus. Résolution AU NIVEAU MODÈLE (jamais dans le contrôleur) pour être
  # réutilisable par la fiche : la fiche demande `find(id)` et renvoie 404 (jamais
  # 403) si l'activité n'est pas dans cet ensemble — le portail est opaque.
  #
  # Une activité (`Project kind: academy`) est accessible si le membre y a une
  # PARTICIPATION : un `Participant` dont le contact est lié au membre
  # (`contacts.member_id`) OU dont l'email du contact vaut celui du membre
  # (comparaison insensible à la casse). Le `Participant` vit dans le bucket du
  # projet (spine « Tout est un Recording ») ; on remonte au projet par
  # `recordings.bucket_id`.
  #
  # UNION avec les ACCÈS ACCORDÉS (ISC-267) : une activité est aussi accessible si
  # le membre en est FORMATEUR — un de ses CONTACTS (résolus par member_id/email,
  # tous hubs) figure parmi les animateurs (`Project#facilitator_ids`, des contacts
  # depuis 2026-10-07). Un formateur non inscrit voit donc l'activité
  # (lecture seule + upload).
  #
  # UNION avec les ACCÈS MY SEMISTO ACCORDÉS (mandat Michael 2026-07-10, parité legacy
  # `academy_trainings.access_contact_ids`) : une activité est aussi accessible si un des
  # CONTACTS du membre (résolus par member_id/email, tous hubs) figure dans
  # `Project#access_contact_ids`. C'est la remise en place du champ legacy : l'organisateur
  # ou le formateur non inscrit voit l'activité « comme si on était participant » (lecture
  # seule, PAS d'upload sauf s'il est AUSSI facilitator — cf. ActivityRights).
  #
  # Cross-hub par construction (LE gain 2026 vs legacy mono-tenant) : les contacts
  # sont hub-scopés, mais l'union par member_id/email traverse tous les hubs — un
  # membre inscrit dans deux hubs voit les deux activités (ISC-280).
  #
  # Les activités ANNULÉES restent visibles (parité legacy : elles retombent dans
  # « Passées » avec le statut « Annulée »). Seules les activités en corbeille
  # (bucket `status: trashed`) sont exclues.
  class AccessibleActivities
    def self.for(member) = new(member)

    def initialize(member)
      @member = member
    end

    # Relation ActiveRecord des activités accessibles (non ordonnée).
    def relation
      return Project.none if @member.nil? || project_ids.empty?

      Project.where(id: project_ids, kind: "academy", is_template: false)
             .where.not(status: "trashed")
    end

    # Liste ordonnée par nom (pour l'Accueil et la liste Academy).
    def all
      Project.preload_academy_session_bounds(relation.order(:name).to_a)
    end

    # Une activité précise si (et seulement si) elle est accessible — nil sinon.
    # Le contrôleur transforme le nil en 404 (jamais 403).
    def find(id)
      relation.find_by(id: id)
    end

    # PARTICIPATIONS RÉELLES seulement (retour Michael 2026-07-11, annuaire) : les
    # activités où le membre est INSCRIT (un `Participant`), SANS l'union des accès
    # accordés — ni formateur (`facilitator_ids`), ni accès My Semisto
    # (`access_contact_ids`). L'annuaire (ISC-276/277) affiche « Activités
    # suivies » : un coordinateur ou un formateur non inscrit ne doit PAS y
    # figurer. Mêmes filtres que `relation` (kind academy, non-template, hors
    # corbeille), ordonnée par nom. `relation`/`all`/`find` restent l'UNION
    # complète (accès portail Academy, ISC-267) — ne pas les confondre.
    def participations
      return [] if @member.nil? || participant_project_ids.empty?

      Project.where(id: participant_project_ids, kind: "academy", is_template: false)
             .where.not(status: "trashed")
             .order(:name)
             .to_a
             .then { |projects| Project.preload_academy_session_bounds(projects) }
    end

    # 2026-10-28 (Michael) — « Mes formations » est l'espace des participant·es.
    # Un formateur n'en a besoin que s'il y a AUSSI une inscription (ou un accès
    # My Semisto accordé) : ses propres activités vivent dans l'Espace formateur.
    def beyond_training_any?
      (participant_project_ids | granted_access_project_ids).any?
    end

    private

    # Ids des projets accessibles : union des inscriptions, des accès formateur ET
    # des accès My Semisto accordés (access_contact_ids). Mémoïsé.
    def project_ids
      @project_ids ||= (participant_project_ids | facilitator_project_ids | granted_access_project_ids)
    end

    # Ids des projets-buckets où le membre a une participation. Mémoïsé (utilisé
    # par `project_ids` ET `participations`).
    def participant_project_ids
      @participant_project_ids ||= begin
        cids = contact_ids
        if cids.empty?
          []
        else
          participant_ids = Participant.where(contact_id: cids).select(:id)
          Recording.active
                   .where(recordable_type: "Participant", recordable_id: participant_ids)
                   .distinct
                   .pluck(:bucket_id)
        end
      end
    end

    # Ids des activités dont le membre est FORMATEUR : un de ses contacts anime
    # l'activité ou une de ses séances (`TrainerActivities`, la définition unique).
    def facilitator_project_ids
      MySemisto::TrainerActivities.for(@member).project_ids
    end

    # Ids des activités où un CONTACT du membre figure dans access_contact_ids (accès
    # My Semisto accordé, parité legacy). jsonb `@>` : `access_contact_ids` contient
    # l'id d'un Contact du membre.
    def granted_access_project_ids
      cids = contact_ids
      return [] if cids.empty?

      # Durcissement : un contact n'ouvre que les activités de SON hub, même si
      # une ligne ancienne portait l'id d'un contact d'un autre hub.
      paires = Contact.where(id: cids).pluck(:id, :hub_id)
      clauses = paires.map { "(projects.hub_id = ? AND projects.access_contact_ids @> ?::jsonb)" }.join(" OR ")
      Project.where(kind: "academy", is_template: false)
             .where.not(status: "trashed")
             .where(clauses, *paires.flat_map { |id, hub_id| [ hub_id, id.to_s ] })
             .pluck(:id)
    end

    # Contacts du membre, tous hubs confondus : lien CRM explicite OU même email.
    def contact_ids
      @contact_ids ||= Contact
        .where("contacts.member_id = :id OR LOWER(contacts.email) = :email",
               id: @member.id, email: @member.email.to_s.downcase)
        .pluck(:id)
    end
  end
end
