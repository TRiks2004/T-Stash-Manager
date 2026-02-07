package app

import "go.uber.org/fx"

type App struct {}

func NewApp(
	cfgPath string,
) *App {
	return &App{}
}

func (a *App) Run() { fx.New(a.CreateApp()).Run() }

func (a *App) CreateApp() fx.Option {
	return fx.Options()
}
