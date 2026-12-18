# Les slides d'un point, telles que la vue réunion les lit (Michael,
# 2026-12-17) : les fichiers à afficher (PDF rendu côté navigateur, ou images),
# le nombre de slides, la slide courante PARTAGÉE et qui projette.
class AgendaSlideDeckResource
  CHEMINS = Rails.application.routes.url_helpers

  def initialize(deck) = @deck = deck

  def to_h
    d = @deck
    {
      id: d.id,
      kind: d.pdf? ? "pdf" : "images",
      label: d.label,
      count: d.page_count,
      files: d.files.map { |f| { name: f.filename.to_s, url: CHEMINS.rails_blob_path(f, disposition: "inline", only_path: true) } },
      uploaded_by: d.uploaded_by&.display_name,
      current_index: d.current_index,
      moved_by: d.moved_by&.display_name,
      moved_by_id: d.moved_by_id,
      projector: d.projector&.display_name,
      projector_id: d.projector_id,
      updated_at: d.updated_at&.iso8601
    }
  end
end
