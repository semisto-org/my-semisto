# Inbound webhook endpoint for chatbots (issue #49). A non-guessable URL token
# authenticates an external service so it can post a single line into ITS
# campfire — nothing else.
#
# Security boundary (mirrors Public::BaseController): it deliberately does NOT
# inherit from ApplicationController — no session Authentication, no Tenancy, no
# Current.hub. The only authority is the token, which resolves to exactly one
# Chatbot, hence exactly one campfire, hence exactly one hub. There is no path
# from here to switch a hub, read a session, or write anywhere but that campfire.
class ChatbotLinesController < ActionController::Base
  # Token-authenticated machine endpoint: no browser session, no CSRF token.
  skip_forgery_protection

  # POST /chatbots/:token/lines
  # Body: { "body": "..." } (JSON) or chatbot_line[body] (form).
  def create
    chatbot = Chatbot.live(params[:token])
    # Unknown OR inactive token → flat 404 (no existence leak, per ISA isolation).
    return head :not_found unless chatbot

    line = chatbot.post_line(line_body)
    if line.persisted?
      head :created
    else
      render json: { errors: line.errors.full_messages }, status: :unprocessable_entity
    end
  end

  private

  def line_body
    params.dig(:chatbot_line, :body) || params[:body]
  end
end
