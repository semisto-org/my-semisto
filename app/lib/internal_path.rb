# Un retour (`return_to`) n'est suivi que s'il reste sur l'application : un
# chemin qui commence par une seule barre. « //hote » et « /\hote » commencent
# aussi par « / », mais un navigateur les lit comme une adresse vers un autre
# hôte, et `redirect_to` lève alors `OpenRedirectError` (une 500, après que la
# pièce a déjà été créée et rapprochée). Les blancs et caractères de contrôle
# sont refusés aussi : le navigateur les retire, si bien que « /\t/hote » finit
# en « //hote ».
module InternalPath
  FORBIDDEN = /[\x00-\x20\x7f\\]/

  module_function

  # Le chemin s'il est sûr, sinon nil (l'appelant retombe sur sa liste).
  def on_dark(value)
    path = value.to_s
    return unless path.start_with?("/") && !path.start_with?("//")
    return if path.match?(FORBIDDEN)

    uri = URI.parse(path)
    path if uri.scheme.nil? && uri.host.nil?
  rescue URI::InvalidURIError
    nil
  end
end
