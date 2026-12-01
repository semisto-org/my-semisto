# ISC-1147 (#1183) — « MOI AUSSI », LE GESTE.
#
# Le contrôleur ne décide RIEN : il traduit un clic en appel de modèle
# (`BuilderRequest#vote!` / `#unvote!`), et un refus du modèle en réponse. Toute
# la règle — l'unicité, l'abonnement, l'auteur qui ne vote pas — vit au modèle,
# donc l'API la rencontre au même endroit.
#
# LA RÉPONSE REMPLACE LE BOUTON PARTOUT OÙ IL EST RENDU. Le même partial sert la
# ligne de liste et la fiche ; une page peut donc porter les deux (une fiche
# n'en a qu'un, mais la liste en a deux cents et le bouton cliqué doit être le
# seul à changer — d'où un sélecteur porté par l'id de la demande, pas un
# `dom_id` unique qu'il aurait fallu inventer deux fois).
class Builder::VotesController < Builder::BaseController
  def create
    @request = demande!(params[:request_id])
    @request.recordable.vote!(Current.user)
    rendre_le_bouton
  rescue BuilderRequest::OwnRequest
    refuser
  end

  def destroy
    @request = demande!(params[:request_id])
    @request.recordable.unvote!(Current.user)
    rendre_le_bouton
  end

  private

  def demande!(id) = visible_recording!("BuilderRequest", id)

  def rendre_le_bouton
    @request.reload
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: builder_request_path(@request) }
    end
  end

  # L'auteur n'a pas de bouton : s'il en arrive un POST, c'est une requête
  # forgée ou un onglet resté ouvert avant que la demande ne devienne la sienne.
  # 403 et pas 422 — ce n'est pas une saisie invalide, c'est un geste interdit.
  def refuser
    respond_to do |format|
      format.turbo_stream { head :forbidden }
      format.html { redirect_to builder_request_path(@request), alert: t("builder.vote.own_request") }
    end
  end
end
