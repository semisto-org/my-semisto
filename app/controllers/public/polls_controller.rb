module Public
  # Academy (2026-10-22) — LA PAGE D'UN SONDAGE, lien ouvert `/poll/:token` :
  # n'importe qui répond en donnant son nom (pas d'email, Michael 2026-10-21) et
  # voit les réponses des autres, comme sur Doodle.
  #
  # Une personne CONNECTÉE (portail My Semisto ou application) est reconnue :
  # elle n'a rien à taper, sa réponse est rattachée à sa fiche membre, et le
  # rappel « Sondage à répondre » s'éteint. Jamais pendant une prise d'identité :
  # un admin qui regarde au nom de quelqu'un ne répond pas à sa place.
  #
  # Une personne sans compte retrouve SA ligne par un cookie signé qui porte le
  # jeton de sa réponse : elle la corrige, elle seule, tant que c'est ouvert.
  class PollsController < ActionController::Base
    include MySemistoSessionCookies

    layout "public"
    allow_browser versions: :modern
    protect_from_forgery with: :exception
    around_action :use_public_locale
    before_action :load_poll

    RESPONSE_COOKIE_TTL = 1.year

    def show
      @mine = own_response
      @response = @mine || @poll.responses.new(name: @member&.display_name)
      # « Se connecter » depuis cette page y ramène, réponse reliée au compte.
      session[:return_to_after_authenticating] = request.url unless @member
      load_board
    end

    def create
      @response = own_response || @poll.responses.new(member: @member)
      name = @member ? (@response.name.presence || @member.display_name) : params[:name]
      @response.record!(name: name, values: params[:answers]&.to_unsafe_h)
      remember(@response) unless @member
      redirect_to public_poll_path(@poll.token, anchor: "reponses"), notice: t("public.poll.saved")
    rescue ActiveRecord::RecordInvalid
      @mine = @response.persisted? ? @response : nil
      load_board
      flash.now[:alert] = @response.errors.full_messages.to_sentence
      render :show, status: :unprocessable_entity
    end

    private

    def load_poll
      @poll = Poll.includes(:items).find_by(token: params[:token].to_s)
      return head(:not_found) unless @poll

      @member = connected_member
    end

    def load_board
      @responses = @poll.responses.includes(:answers).to_a
      @tally = @poll.tally if @poll.dates?
    end

    # La réponse de la personne : celle de son compte, sinon celle que son
    # navigateur a gardée.
    def own_response
      return @poll.responses.find_by(member_id: @member.id) if @member

      token = remembered_tokens[@poll.id.to_s]
      token && @poll.responses.find_by(edit_token: token, member_id: nil)
    end

    def remembered_tokens
      value = cookies.signed[:sondages]
      value.is_a?(Hash) ? value : {}
    end

    def remember(response)
      tokens = remembered_tokens.merge(@poll.id.to_s => response.edit_token)
      cookies.signed[:sondages] = { value: tokens.to_a.last(50).to_h, expires: RESPONSE_COOKIE_TTL.from_now,
                                    httponly: true, same_site: :lax }
    end

    def connected_member
      return nil if cookies.signed[IMPERSONATION_COOKIE].present? || cookies.signed[:impersonation_id].present?

      member_id = cookies.signed[SESSION_COOKIE]
      member = Member.find_by(id: member_id) if member_id.present?
      member || (cookies.signed[:session_id].present? && Session.find_by(id: cookies.signed[:session_id])&.user&.member) || nil
    end

    def use_public_locale(&action)
      I18n.with_locale(I18n.default_locale, &action)
    end
  end
end
