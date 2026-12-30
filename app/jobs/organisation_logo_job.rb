# Fetches the logo of an organisation, after its website was typed or changed
# (`Contact#look_for_logo`), or from the address of a picture (`image_url`, a
# choice someone made). A logo chosen or removed by someone is left alone.
class OrganisationLogoJob < ApplicationJob
  queue_as :default

  discard_on ActiveJob::DeserializationError
  discard_on OrganisationLogo::Unreadable

  def perform(contact, image_url: nil)
    return OrganisationLogo.choose_from_url!(contact, image_url) if image_url
    return if OrganisationLogo.locked?(contact)

    OrganisationLogo.search!(contact)
  end
end
