module Conception
  # ISC-1386 (#1326) — PUBLIER UNE VERSION DU PLAN EN CARTE PUBLIQUE.
  #
  # Le geste part de la timeline des versions : une version NOMMÉE porte
  # « Publier cette version », et le panneau qui s'ouvre règle l'adresse, la
  # vue par défaut et ce qu'on montre. Toutes les écritures sont derrière le
  # rôle éditeur (`ensure_editor!`), comme le reste du canvas.
  #
  # Une publication par design : republier une autre version RÉUTILISE la même
  # publication — l'adresse ne bouge pas, c'est la décision de Michael du
  # 2026-09-19. Retirer puis republier réutilise aussi la même : le slug survit,
  # sinon retirer une carte le temps d'une correction coûterait son adresse.
  class PublicationsController < BaseController
    # Le panneau de réglages, en frame — ouvert depuis la timeline.
    def new
      design = design_from_params
      return unless ensure_editor!(design.id)

      version = design_recording!("DesignVersion", params.require(:version_id))
      render_panel(design, version, publication_for(design)&.recordable || PlanPublication.new(
        slug: PlanPublication.slug_for(design.name), settings: {}
      ))
    end

    # Publier ou republier. Le `design_version_id` change, le slug non — sauf
    # si l'éditeur l'a explicitement réécrit dans le panneau.
    def create
      design = design_from_params
      return unless ensure_editor!(design.id)

      version = design_recording!("DesignVersion", params.require(:version_id))
      recording = publication_for(design)
      publication = recording&.recordable

      if publication
        publication.settings = settings_from_params(publication.settings)
        publication.design_version = version.recordable
        publication.published_at = Time.current
        publication.unpublished_at = nil
        apply_slug(publication)
        return render_panel(design, version, publication, status: :unprocessable_entity) unless publication.save
      else
        publication = PlanPublication.new(
          design_version: version.recordable, design_project_id: design.id,
          slug: requested_slug.presence || PlanPublication.slug_for(design.name),
          settings: settings_from_params({}), published_at: Time.current
        )
        return render_panel(design, version, publication, status: :unprocessable_entity) unless publication.valid?

        recording = Recording.compose!(bucket: design, creator: Current.user,
                                       parent: concept_recording_of(design),
                                       recordable: publication, title: publication.display_title)
      end

      recording.record_event!(actor: Current.user, action: "published",
                              details: { "version" => version.title, "slug" => publication.slug })
      broadcast_conception_change!(design.id, kind: "published", payload: { "slug" => publication.slug })
      redirect_to conception_versions_path(design_id: design.id), status: :see_other
    end

    # Réglages seuls : l'adresse, le titre, l'intro, la vue — sans changer la
    # version publiée.
    def update
      design = design_from_params
      return unless ensure_editor!(design.id)

      recording = publication_for(design) || raise(ActiveRecord::RecordNotFound)
      publication = recording.recordable
      publication.settings = settings_from_params(publication.settings)
      apply_slug(publication)
      unless publication.save
        return render_panel(design, recording_of_version(publication), publication, status: :unprocessable_entity)
      end

      recording.update!(title: publication.display_title)
      broadcast_conception_change!(design.id, kind: "published", payload: { "slug" => publication.slug })
      redirect_to conception_versions_path(design_id: design.id), status: :see_other
    end

    # Retirer la publication. La ligne reste (elle garde le slug et l'histoire) ;
    # c'est `unpublished_at` qui éteint l'adresse — et la page publique répond
    # 410, pas 404 : un 404 laisserait croire à une faute de frappe.
    def destroy
      design = design_from_params
      return unless ensure_editor!(design.id)

      recording = publication_for(design) || raise(ActiveRecord::RecordNotFound)
      recording.recordable.unpublish!
      recording.record_event!(actor: Current.user, action: "unpublished",
                              details: { "slug" => recording.recordable.slug })
      broadcast_conception_change!(design.id, kind: "unpublished")
      redirect_to conception_versions_path(design_id: design.id), status: :see_other
    end

    private

    def design_from_params = hub_design_projects.find(params.require(:design_id))

    # La publication du design — active d'abord, à défaut la dernière retirée
    # (c'est elle qui porte le slug qu'on veut reprendre).
    def publication_for(design)
      design_recordings.active.where(bucket_id: design.id, recordable_type: "PlanPublication")
                       .preload(:recordable).to_a
                       .max_by { |r| [ r.recordable.active? ? 1 : 0, r.created_at ] }
    end

    # Borné aux designs qu'on coordonne, comme tout le reste de ce socle : ce
    # recording ne sert qu'à réafficher le panneau, mais une résolution non
    # bornée reste une résolution non bornée.
    def recording_of_version(publication)
      design_recordings.where(recordable_type: "DesignVersion", recordable_id: publication.design_version_id).first
    end

    def requested_slug = params.dig(:plan_publication, :slug).to_s.strip.downcase

    # Renommer plutôt qu'assigner : l'ancienne adresse rejoint l'historique et
    # continue de rediriger 301 pendant 30 jours.
    def apply_slug(publication)
      wanted = requested_slug
      return if wanted.blank? || wanted == publication.slug

      publication.rename_slug(wanted)
    end

    # Les réglages fusionnent : le panneau n'envoie que ce qu'il montre, et un
    # champ absent ne doit pas effacer un réglage posé ailleurs.
    def settings_from_params(current)
      p = params.fetch(:plan_publication, {})
      bool = ActiveModel::Type::Boolean.new
      current.merge(
        "title" => p[:title].to_s.strip.first(120),
        "intro" => p[:intro].to_s.strip.first(600),
        "show_patches" => p.key?(:show_patches) ? bool.cast(p[:show_patches]) || false : true,
        "show_background" => p.key?(:show_background) ? bool.cast(p[:show_background]) || false : true,
        "camera" => { "x" => p[:camera_x].to_f, "y" => p[:camera_y].to_f,
                      "s" => (p[:camera_s].presence || 1).to_f }
      )
    end

    def render_panel(design, version, publication, status: :ok)
      render partial: "projects/conception_editors/publication_panel",
             locals: { design: design, version: version, publication: publication },
             layout: false, status: status
    end
  end
end
