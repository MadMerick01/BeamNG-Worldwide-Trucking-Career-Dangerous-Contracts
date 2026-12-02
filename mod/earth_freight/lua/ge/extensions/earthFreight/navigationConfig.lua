-- Distribution configuration. Activate an endpoint after satisfying its usage requirements.
return {
  endpoint = nil, -- Full /route URL of an authorised Valhalla service.
  clientId = nil, -- Stable application identifier agreed with the hosting service.
  publicEnabled = false, -- Required for the FOSSGIS public demo.
}
