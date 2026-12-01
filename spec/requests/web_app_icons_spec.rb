require 'rails_helper'

RSpec.describe 'Web app icons' do
  describe 'GET /manifest.json' do
    let(:sources) { response.parsed_body['icons'].pluck('src') }

    before { get '/manifest.json' }

    it { expect(response).to have_http_status(:ok) }
    it { expect(response.media_type).to eq('application/manifest+json') }

    it 'rewrites icon sources to digested asset paths' do
      expect(sources).to include(ActionController::Base.helpers.asset_path('images/govuk-icon-512.png'))
    end

    it 'does not contain undigested icon paths' do
      expect(sources).not_to include('images/favicon.svg')
    end

    it 'does not set cookies on the publicly cacheable response' do
      expect(response.headers['Set-Cookie']).to be_nil
    end
  end

  %w[
    /apple-touch-icon.png
    /apple-touch-icon-precomposed.png
    /apple-touch-icon-120x120.png
    /apple-touch-icon-167x167-precomposed.png
    /packs/media/images/govuk-apple-touch-icon-7e22b25b.png
    /packs/media/images/govuk-apple-touch-icon-180x180-f9fe1555.png
  ].each do |path|
    describe "GET #{path}" do
      before { get path }

      it { expect(response).to have_http_status(:found) }
      it { expect(response).to redirect_to(ActionController::Base.helpers.asset_path('images/govuk-icon-180.png')) }
    end
  end
end
