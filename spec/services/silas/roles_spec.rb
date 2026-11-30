require 'rails_helper'

RSpec.describe Silas::Roles do
  subject(:role_mapping) { described_class.new(raw) }

  let(:raw) { { 'LAA_APP_ROLES' => laa_roles } }
  let(:laa_roles) { [] }

  describe '#empty?' do
    context 'with only blank roles' do
      let(:laa_roles) { ['', ' ', nil] }

      it { is_expected.to be_empty }
    end

    context 'without the role claim' do
      let(:raw) { {} }

      it { is_expected.to be_empty }
    end

    context 'with unrecognised roles' do
      let(:laa_roles) { ['Unknown'] }

      it { is_expected.not_to be_empty }
    end
  end

  describe 'role claim selection' do
    context 'with only the legacy LAA_ROLES claim' do
      let(:raw) { { 'LAA_ROLES' => ['Caseworker'] } }

      it 'falls back to LAA_ROLES' do
        expect(role_mapping.case_worker_roles).to eq ['case_worker']
      end
    end

    context 'with both LAA_APP_ROLES and LAA_ROLES claims' do
      let(:raw) { { 'LAA_APP_ROLES' => ['Advocate'], 'LAA_ROLES' => ['Caseworker'] } }

      it 'prefers LAA_APP_ROLES' do
        expect(role_mapping.persona_type).to eq ExternalUser.name
      end
    end

    context 'with an empty LAA_APP_ROLES claim alongside LAA_ROLES' do
      let(:raw) { { 'LAA_APP_ROLES' => [], 'LAA_ROLES' => ['Caseworker'] } }

      it { is_expected.to be_empty }
    end
  end

  describe '#case_worker_roles' do
    let(:laa_roles) do
      [' Caseworker ', 'Provider Management', 'LAA Administrator', 'Caseworker', 'Advocate', 'Unknown', '', nil]
    end

    it 'normalises, maps and deduplicates only internal roles' do
      expect(role_mapping.case_worker_roles).to eq %w[case_worker provider_management admin]
    end

    context 'with a single string role' do
      let(:laa_roles) { ' Caseworker ' }

      it 'accepts the role without an array' do
        expect(role_mapping.case_worker_roles).to eq ['case_worker']
      end
    end

    context 'without recognised internal roles' do
      let(:laa_roles) { %w[Advocate Unknown] }

      it 'returns no roles' do
        expect(role_mapping.case_worker_roles).to be_empty
      end
    end
  end

  describe '#external_user_roles' do
    let(:laa_roles) { [' Advocate ', 'Litigator', 'Administrator', 'Advocate', 'Caseworker', 'Unknown', '', nil] }

    it 'normalises, maps and deduplicates only external roles' do
      expect(role_mapping.external_user_roles).to eq %w[advocate litigator admin]
    end

    ['Advocate Admin', 'Litigator Admin'].each do |role|
      context "with the legacy #{role} role" do
        let(:laa_roles) { [role] }

        it 'maps the alias to the administrator role' do
          expect(role_mapping.external_user_roles).to eq ['admin']
        end
      end
    end

    context 'without recognised external roles' do
      let(:laa_roles) { %w[Caseworker Unknown] }

      it 'returns no roles' do
        expect(role_mapping.external_user_roles).to be_empty
      end
    end
  end

  describe '#persona_type' do
    [
      [%w[Caseworker Advocate] + ['Super Administrator'], 'SuperAdmin'],
      [%w[Caseworker Advocate], 'ExternalUser'],
      [['Caseworker'], 'CaseWorker'],
      [['Beta Tester'], 'CaseWorker'],
      [['Unknown'], nil],
      [[], nil]
    ].each do |roles, persona_type|
      context "with #{roles.inspect} roles" do
        let(:laa_roles) { roles }

        it 'preserves persona precedence' do
          expect(role_mapping.persona_type).to eq persona_type
        end
      end
    end
  end

  describe '#validate_super_admin!' do
    context 'without the role claim' do
      let(:raw) { {} }

      it 'rejects sign-in' do
        expect { role_mapping.validate_super_admin! }.to raise_error(described_class::NoApplicableRoles)
      end
    end

    [
      ['Super Administrator'],
      ' Super Administrator '
    ].each do |roles|
      context "with #{roles.inspect} supplied roles" do
        let(:laa_roles) { roles }

        it 'accepts the superadmin role' do
          expect { role_mapping.validate_super_admin! }.not_to raise_error
        end
      end
    end

    [
      ['Caseworker', 'Super Administrator'],
      ['Advocate', 'Super Administrator'],
      ['Unknown', 'Super Administrator'],
      ['Super Administrator', 'Super Administrator']
    ].each do |roles|
      context "with #{roles.inspect} supplied roles" do
        let(:laa_roles) { roles }

        it 'rejects the superadmin role when it is not the only role' do
          expect { role_mapping.validate_super_admin! }.to raise_error(described_class::NoApplicableRoles)
        end
      end
    end

    context 'with internal and external roles' do
      let(:laa_roles) { ['Caseworker', 'Super Administrator', 'Advocate'] }

      it 'rejects sign-in even with the superadmin role' do
        expect { role_mapping.validate_super_admin! }.to raise_error(described_class::MixedPersonaRoles)
      end
    end

    [[], nil, ['', ' ', nil], ['Unknown'], ['LAA Administrator']].each do |roles|
      context "with #{roles.inspect} supplied roles" do
        let(:laa_roles) { roles }

        it 'rejects roles without superadmin authorisation' do
          expect { role_mapping.validate_super_admin! }.to raise_error(
            described_class::NoApplicableRoles, 'No applicable roles found in LAA_APP_ROLES'
          )
        end
      end
    end
  end

  describe '#sync!' do
    let(:user) { create(:case_worker).user }
    let(:laa_roles) { ['Caseworker', 'LAA Administrator'] }

    {
      case_worker: [['Caseworker', 'LAA Administrator'], %w[case_worker admin]],
      external_user: [%w[Advocate Administrator], %w[advocate admin]]
    }.each do |persona, (roles, expected_roles)|
      context "with a #{persona}" do
        let(:user) { create(persona).user }
        let(:laa_roles) { roles }

        it 'persists only the roles appropriate to the existing persona' do
          role_mapping.sync!(user)
          expect(user.persona.reload.roles).to eq expected_roles
        end
      end
    end

    %i[case_worker external_user].each do |persona|
      context "with mixed persona roles for a #{persona}" do
        let(:user) { create(persona, :admin).user }
        let(:laa_roles) { %w[Caseworker Advocate] }

        it 'rejects synchronisation without changing stored roles', :aggregate_failures do
          expect do
            expect { role_mapping.sync!(user) }.to raise_error(described_class::MixedPersonaRoles)
          end.not_to change { user.persona.reload.roles }
        end
      end
    end

    {
      agfs: %w[advocate admin],
      lgfs: %w[litigator admin],
      agfs_lgfs: %w[advocate litigator admin]
    }.each do |provider_trait, expected_roles|
      context "with an #{provider_trait} provider" do
        let(:provider) { create(:provider, provider_trait) }
        let(:user) { create(:external_user, provider:, roles: ['admin']).user }
        let(:laa_roles) { %w[Advocate Litigator Administrator] }

        it 'persists only roles permitted by the provider' do
          role_mapping.sync!(user)
          expect(user.persona.reload.roles).to eq expected_roles
        end
      end
    end

    { agfs: ['Litigator'], lgfs: ['Advocate'] }.each do |provider_trait, roles|
      context "with only roles outside the #{provider_trait} provider entitlements" do
        let(:provider) { create(:provider, provider_trait) }
        let(:user) { create(:external_user, :admin, provider:).user }
        let(:laa_roles) { roles }

        it 'rejects synchronisation without changing stored roles', :aggregate_failures do
          expect do
            expect { role_mapping.sync!(user) }.to raise_error(described_class::NoApplicableRoles)
          end.not_to change { user.persona.reload.roles }
        end
      end
    end

    context 'with a previously stored role outside the provider entitlements' do
      let(:user) { create(:external_user, roles: %w[advocate litigator]).user }
      let(:laa_roles) { %w[Advocate Litigator] }

      it 'removes the role no longer permitted by the provider' do
        role_mapping.sync!(user)
        expect(user.persona.reload.roles).to eq ['advocate']
      end
    end

    context 'when SiLAS revokes beta tester access' do
      let(:user) { create(:case_worker, roles: %w[admin case_worker provider_management beta_tester]).user }
      let(:laa_roles) { ['Caseworker'] }

      it 'removes beta tester access along with other revoked roles' do
        role_mapping.sync!(user)
        expect(user.persona.reload.roles).to eq ['case_worker']
      end

      [[], ['Unknown'], ['beta_tester']].each do |roles|
        context "with #{roles.inspect} supplied SiLAS roles" do
          let(:laa_roles) { roles }

          it 'rejects synchronisation without applicable SiLAS roles', :aggregate_failures do
            expect do
              expect { role_mapping.sync!(user) }.to raise_error(described_class::NoApplicableRoles)
            end.not_to change { user.persona.reload.roles }
          end
        end
      end
    end

    context 'when SiLAS grants beta tester access' do
      let(:laa_roles) { ['Caseworker', ' Beta Tester '] }

      it 'adds beta tester to the case worker roles' do
        role_mapping.sync!(user)
        expect(user.persona.reload.roles).to eq %w[case_worker beta_tester]
      end
    end

    [['Beta Tester'], ['Beta Tester', 'Unknown']].each do |roles|
      context "when the only recognised role is beta tester in #{roles.inspect}" do
        let(:laa_roles) { roles }

        it 'rejects synchronisation without changing stored roles', :aggregate_failures do
          expect do
            expect { role_mapping.sync!(user) }.to raise_error(described_class::NoApplicableRoles)
          end.not_to change { user.persona.reload.roles }
        end
      end
    end

    { 'LAA Administrator' => 'admin', 'Provider Management' => 'provider_management' }.each do |role, expected|
      context "when SiLAS supplies beta tester with #{role}" do
        let(:laa_roles) { [role, 'Beta Tester'] }

        it 'accepts and synchronises the roles' do
          role_mapping.sync!(user)
          expect(user.persona.reload.roles).to eq [expected, 'beta_tester']
        end
      end
    end

    context 'when SiLAS supplies beta tester and an external role' do
      let(:laa_roles) { ['Beta Tester', 'Advocate'] }

      it 'rejects mixed personas without changing stored roles', :aggregate_failures do
        expect do
          expect { role_mapping.sync!(user) }.to raise_error(described_class::MixedPersonaRoles)
        end.not_to change { user.persona.reload.roles }
      end
    end

    context 'without the role claim' do
      let(:raw) { {} }

      it 'rejects synchronisation without changing the current roles', :aggregate_failures do
        expect do
          expect { role_mapping.sync!(user) }.to raise_error(described_class::NoApplicableRoles)
        end.not_to change { user.persona.reload.roles }
      end
    end

    [[], nil, ['', ' ', nil], ['Unknown'], ['Advocate'], ['Super Administrator']].each do |roles|
      context "with #{roles.inspect} incoming roles" do
        let(:laa_roles) { roles }

        it 'rejects synchronisation without changing the current roles', :aggregate_failures do
          expect do
            expect { role_mapping.sync!(user) }.to raise_error(
              described_class::NoApplicableRoles, 'No applicable roles found in LAA_APP_ROLES'
            )
          end.not_to change { user.persona.reload.roles }
        end
      end
    end

    context 'when updating roles fails' do
      before do
        allow(user.persona).to receive(:update!).and_raise(ActiveRecord::RecordInvalid.new(user.persona))
      end

      it 'propagates the error' do
        expect { role_mapping.sync!(user) }.to raise_error(ActiveRecord::RecordInvalid)
      end
    end

    context 'with a superadmin' do
      let(:user) { create(:super_admin).user }
      let(:laa_roles) { %w[Caseworker Advocate] }

      it 'does not update the persona' do
        expect { role_mapping.sync!(user) }.not_to change { user.persona.reload.updated_at }
      end
    end

    context 'without a persona' do
      it 'does not try to synchronise roles' do
        expect { role_mapping.sync!(User.new) }.not_to raise_error
      end
    end
  end
end
