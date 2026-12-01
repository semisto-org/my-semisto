module MySemisto
  # Albums photos des activités Academy, pour la liste du portail (retour Michael
  # 2026-07-11 : voir d'un coup d'œil s'il y a des photos SANS ouvrir la fiche).
  # Un album vit au niveau de l'activité (`Project#photo_album_url`, édité dans
  # Academio) OU d'une séance (`ScheduleEntry#photo_album_url`, édité par un
  # formateur sur le portail) — jamais un modèle parallèle.
  module ActivityAlbums
    module_function

    # `{ project_id => true }` pour les activités ayant AU MOINS un album (activité
    # OU séance active), en deux requêtes groupées — jamais de N+1 par carte
    # (pattern `counts_for` de la liste Academy).
    def flags_for(project_ids)
      return {} if project_ids.blank?

      own = Project.where(id: project_ids).where.not(photo_album_url: [ nil, "" ]).pluck(:id)
      via_sessions = Recording.active
                              .where(recordable_type: "ScheduleEntry", bucket_id: project_ids)
                              .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                              .where("se.photo_album_url IS NOT NULL AND se.photo_album_url <> ''")
                              .distinct
                              .pluck(:bucket_id)

      (own | via_sessions).index_with { true }
    end
  end
end
