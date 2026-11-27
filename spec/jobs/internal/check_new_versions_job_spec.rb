require 'rails_helper'

RSpec.describe Internal::CheckNewVersionsJob do
  subject(:job) { described_class.perform_now }

  it 'updates the latest tuntas version in redis' do
    data = { 'version' => '1.2.3' }
    allow(Rails.env).to receive(:production?).and_return(true)
    allow(TuntasHub).to receive(:sync_with_hub).and_return(data)
    job
    expect(TuntasHub).to have_received(:sync_with_hub)
    expect(Redis::Alfred.get(Redis::Alfred::LATEST_TUNTAS_VERSION)).to eq data['version']
  end

  it 'leaves the stored version untouched when hub telemetry is off' do
    allow(Rails.env).to receive(:production?).and_return(true)
    allow(TuntasHub).to receive(:sync_with_hub).and_return(nil)
    Redis::Alfred.set(Redis::Alfred::LATEST_TUNTAS_VERSION, '1.0.0')

    expect { job }.not_to raise_error
    expect(Redis::Alfred.get(Redis::Alfred::LATEST_TUNTAS_VERSION)).to eq '1.0.0'
  end
end
