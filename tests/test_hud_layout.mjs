import test from 'node:test'
import assert from 'node:assert/strict'
import {app,html} from './hud_fixture.mjs'
test('compact dashboard labels retain the complete action in the title',()=>{
  const s=app().scope
  assert.equal(s.dashLabel({kind:'licence',label:'Get Road Train Master licence · $150,000'}),'Get licence')
  assert.equal(s.dashLabel({kind:'garage',label:'Parts bill · $123,456: pay or undo'}),'Review bill')
  assert.equal(s.dashLabel({label:'Deliver'}),'Deliver')
  assert.match(html,/ng-attr-title="{{dashAction\(data\).label}}"/)
  assert.match(html,/container-type:inline-size/)
})
