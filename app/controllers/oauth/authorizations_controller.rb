module Oauth
  # GET/POST /oauth/authorize — LE CONSENTEMENT.
  #
  # C'est le seul écran du parcours : la personne, connectée à Terranova (la
  # garde d'`ApplicationController` la renvoie à la connexion puis ICI), voit
  # QUEL client demande l'accès, choisit le hub par défaut, et accepte ou
  # refuse. Rien n'est jamais accordé sans ce clic.
  #
  # Les erreurs se partagent en deux, comme le veut RFC 6749 §4.1.2.1 : un
  # client inconnu ou une adresse de retour non enregistrée s'affichent ICI
  # (rediriger vers une adresse non vérifiée ferait de Terranova un tremplin) ;
  # tout le reste revient au client par son adresse de retour.
  class AuthorizationsController < ApplicationController
    layout "public"

    before_action :load_request

    def new
      @hubs = Current.user.memberships.includes(:hub).map(&:hub).sort_by(&:name)
      @hub_id = Current.hub&.id
      render :new
    end

    def create
      return redirect_back_to_client(error: "access_denied") unless params[:decision] == "allow"

      membership = Current.user.memberships.find_by(hub_id: params[:hub_id])
      return redirect_back_to_client(error: "access_denied") unless membership

      code = OauthAuthorizationCode.create!(
        user: Current.user, hub: membership.hub,
        client_id: @client.client_id, client_name: @client.name,
        redirect_uri: @redirect_uri, code_challenge: params[:code_challenge]
      )
      redirect_back_to_client(code: code.raw_code)
    end

    private

    def load_request
      @client = Oauth::Client.find(params[:client_id])
      return render_invalid_request(:unknown_client) unless @client

      @redirect_uri = params[:redirect_uri].presence
      @redirect_uri ||= @client.redirect_uris.first if @client.redirect_uris.one?
      return render_invalid_request(:bad_redirect_uri) unless @client.redirect_uri_allowed?(@redirect_uri)

      return redirect_back_to_client(error: "unsupported_response_type") unless params[:response_type] == "code"
      if params[:code_challenge].blank? || params[:code_challenge_method] != "S256"
        return redirect_back_to_client(error: "invalid_request", error_description: "PKCE S256 requis")
      end
      return redirect_back_to_client(error: "access_denied", error_description: "aucun hub") if Current.user.memberships.none?

      @request_params = params.permit(:client_id, :response_type, :code_challenge, :code_challenge_method,
                                      :state, :scope, :resource).to_h.merge("redirect_uri" => @redirect_uri)
    end

    def render_invalid_request(reason)
      @reason = reason
      render :error, status: :bad_request
    end

    def redirect_back_to_client(**result)
      result = result.merge(state: params[:state].presence, iss: request.base_url).compact
      uri = URI.parse(@redirect_uri)
      uri.query = [ uri.query.presence, result.to_query ].compact.join("&")
      redirect_to uri.to_s, allow_other_host: true
    end
  end
end
