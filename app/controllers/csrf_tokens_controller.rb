# #751 — LE JETON CSRF FRAIS, POUR LA FILE DE SYNCHRONISATION.
#
# Un iPad reste trois heures hors ligne avec, en mémoire, le jeton d'anti-forgery
# de la page telle qu'elle a été chargée. Au retour du réseau, rejouer les
# écritures avec ce jeton-là échoue : la session a tourné entre-temps
# (`rotate_csrf_token` à chaque nouvelle session Rails). L'écriture serait perdue
# pour une raison qui n'a rien à voir avec elle.
#
# D'où cette porte minuscule : la file rafraîchit son jeton AVANT de rejouer, et
# le rejoue une fois de plus si un 422 tombe malgré tout. Elle ne révèle rien —
# elle exige d'être authentifié (`ApplicationController`), et un jeton CSRF n'a
# de valeur que dans la session qui le porte déjà.
class CsrfTokensController < ApplicationController
  def show
    render json: { token: form_authenticity_token }
  end
end
