class InboxForwardsController < ApplicationController
  before_action :require_hub

  # Reader for a single forwarded email (#47 / ISC-21). Hub-scoped via
  # Recording.in_hub so a forward from another hub's inbox can never be opened.
  def show
    @forward = visible_recording!("InboxForward", params[:id])
    @inbox_forward = @forward.recordable
    # #819 — le fil standard lit la NATURE de chaque commentaire, et un
    # « reply » va chercher sur son parent l'adresse à qui il est parti
    # (`Comment#reply_to_email`). Le parent est ce transfert-ci pour tous : on le
    # précharge plutôt que de le redemander une fois par ligne.
    @comments = @forward.comments.includes(:recordable, :creator, parent: :recordable)
    @forward.mark_read!(Current.user)
  end
end
