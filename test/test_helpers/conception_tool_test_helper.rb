# Epic #1014 — la page de l'outil « Conception » d'un projet design est celle de
# son recordable racine (`/concepts/:id`). Les tests n'ont pas à savoir comment
# cette racine se pose : ils demandent l'URL, comme un lien de l'app le fait via
# `project_conception_path`.
module ConceptionToolTestHelper
  # La racine de l'outil `plan` du projet — posée si elle manque, exactement
  # comme `Projects::ConceptionsController` et l'éditeur le font.
  def conception_root(design, creator: nil)
    design.tools.find_by(kind: "plan")&.root_recording ||
      design.install_tool!(kind: "plan", creator: creator || design.creator).root_recording
  end

  # L'URL de la page de l'outil « Conception » de ce projet design.
  def conception_tool_path(design, creator: nil)
    Rails.application.routes.url_helpers.concept_path(conception_root(design, creator: creator))
  end

  # Une route disparue : `recognize_path` refuse de la reconnaître. On ne peut pas
  # la sonder par un GET — l'helper d'URL n'existe plus non plus.
  def assert_route_absente(path, method: :get)
    Rails.application.routes.recognize_path(path, method: method)
    flunk "la route #{method.to_s.upcase} #{path} existe encore"
  rescue ActionController::RoutingError
    assert true
  end
end
