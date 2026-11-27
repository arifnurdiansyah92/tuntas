require 'rails_helper'

RSpec.describe Captain::ResetResponseUsageJob do
  it 'starts every account with response usage over at zero' do
    used = create(:account, custom_attributes: { 'captain_responses_usage' => 42, 'plan_name' => 'business' })
    unused = create(:account)

    described_class.perform_now

    expect(used.reload.custom_attributes).to include('captain_responses_usage' => 0, 'plan_name' => 'business')
    expect(unused.reload.custom_attributes).not_to have_key('captain_responses_usage')
  end
end
