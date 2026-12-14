// First launch, in the island: 1 language, 2 city, 3 messengers — always « Étape n/3 » and the button to press.
import { useState } from 'react'
import { set } from './store'
import { t } from './i18n'
import { Icon, Lockup } from './ui'
import { AddAccounts, CitySearch, LangPicker } from './tabs'

export function Onboarding() {
  const [step, setStep] = useState(0)
  const N = 3
  const titles = [t('pickLang'), t('pickCity'), t('pickApps')]
  const hints = ['', t('pickCityHint'), t('pickAppsHint')]
  return (
    <div className="onboard">
      <div className="onboard-art" />
      <div className="onboard-body">
        <div className="onboard-top"><Lockup size={17} /><span className="muted small num">{t('step')} {step + 1}/{N}</span></div>
        {step === 0 && <h1 className="onboard-title">{t('welcome')}<br /><em>{t('welcome2')}</em></h1>}
        <h2>{titles[step]}</h2>
        {hints[step] && <div className="muted small">{hints[step]}</div>}
        <div className="onboard-main">
          {step === 0 && <LangPicker />}
          {step === 1 && <CitySearch onPick={() => setStep(2)} />}
          {step === 2 && <AddAccounts />}
        </div>
        <div className="onboard-foot">
          {step > 0 ? <button className="btn ghost" onClick={() => setStep(step - 1)}><Icon name="back" size={14} />{t('back')}</button> : <span />}
          <span className="muted small">{step === N - 1 ? t('hoverHint') : ''}</span>
          {step < N - 1
            ? <button className="btn rose" onClick={() => setStep(step + 1)}>{t('next')}<Icon name="chevron" size={14} /></button>
            : <button className="btn rose" onClick={() => set({ onboarded: true, open: false })}>{t('finish')}<Icon name="chevron" size={14} /></button>}
        </div>
      </div>
    </div>
  )
}
