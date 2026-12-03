# Un retour (`return_to`) n'est suivi que s'il reste sur l'application : un
# chemin qui commence par une seule barre. « //hote » et « /\hote » commencent
# aussi par « / », mais un navigateur les lit comme une adresse vers un autre
# hôte, et `redirect_to` lève alors `OpenRedirectError` (une 500, après que la
# pièce a déjà été créée et rapprochée). Les blancs et caractères de contrôle
# sont refusés aussi : le navigateur les retire, si bien que « /\t/hote » finit
# en « //hote ».
module CheminInterne
  INTERDITS = /[\x00-\x20\x7f\\]/

  module_function

  # Le chemin s'il est sûr, sinon nil (l'appelant retombe sur sa liste).
  def sur(valeur)
    chemin = valeur.to_s
    return unless chemin.start_with?("/") && !chemin.start_with?("//")
    return if chemin.match?(INTERDITS)

    uri = URI.parse(chemin)
    chemin if uri.scheme.nil? && uri.host.nil?
  rescue URI::InvalidURIError
    nil
  end
end
