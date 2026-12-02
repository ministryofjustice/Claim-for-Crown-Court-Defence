class WebAppManifestsController < ApplicationController
  skip_load_and_authorize_resource
  skip_before_action :set_default_cookie_usage

  def show
    manifest = JSON.parse(Rails.application.assets.resolver.read('manifest.json'))
    manifest['icons'].each { |icon| icon['src'] = helpers.asset_path(icon['src']) }

    expires_in 1.day, public: true
    render json: manifest, content_type: Mime[:webmanifest]
  end
end
