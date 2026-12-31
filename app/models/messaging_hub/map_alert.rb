class MessagingHub
  # Terranova says that a message was written on a map of the hub's team
  # (`Api::V1::TerranovaAlertsController`), and whom it reaches there. Those we
  # know are warned here, as for a direct message, and by nobody else: the
  # Messagerie moves, their devices ring. Nothing of the message is kept.
  # `side`: "client" when it is said with the people the project is for.
  class MapAlert
    def initialize(hub:, map:, message:, side: "team")
      @hub = hub
      @map = map
      @message = message
      @side = side
    end

    # `people`: [{id, email, mentioned, phone (Terranova's own app rings on
    # theirs), emails (they want some)}]. Returns the ids of those warned.
    def deliver(people)
      people.filter_map do |person|
        user = user_for(person["email"])
        next unless user

        warn!(user, person)
        person["id"]
      end
    end

    private

    # One person who proved this address is theirs, as `MapRooms` reads for them.
    def user_for(email)
      email = email.to_s.strip.downcase
      return if email.blank?

      ids = @hub.users.where(kind: "human", email_unproven: false, email_address: email).ids
      ids |= @hub.users.joins(member: :secondary_emails).merge(MemberEmail.confirmed).where(member_emails: { email: email }).ids
      User.find(ids.sole) if ids.one?
    end

    def warn!(user, person)
      MessagingHub::Diffusion.map!(user, @hub, @map["id"])
      return if person["phone"]

      devices = user.web_push_enabled? && WebPushService.configured? && user.push_subscriptions.exists?
      if devices
        ring(user) unless user.notifications_silenced? || user.in_quiet_hours?
      elsif person["mentioned"] && person["emails"]
        # No device to ring on: someone who calls them reaches them by e-mail.
        MapMessageMailer.mentioned(user, @hub, @map, @message, @side).deliver_later
      end
    end

    # A client's words are told apart before they are opened.
    def title = @side == "client" ? I18n.t("mailers.map_message.with_client", map: @map["name"]) : @map["name"]

    def ring(user)
      WebPushService.deliver(user: user, title: title, body: "#{@message["author"]} · #{@message["excerpt"]}",
                             path: MessagingHub::Links.map(@map["id"], side: @side, message: @message["id"], thread: @message["parent_id"], hub: @hub.id))
    end
  end
end
