from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from api.routers import vendors, payments, budget, tasks, guests, comms, ai

app = FastAPI(title="Everly API")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["https://everly.vercel.app", "http://localhost:3000"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(vendors.router,  prefix="/api/py/vendors",  tags=["vendors"])
app.include_router(payments.router, prefix="/api/py/payments", tags=["payments"])
app.include_router(budget.router,   prefix="/api/py/budget",   tags=["budget"])
app.include_router(tasks.router,    prefix="/api/py/tasks",    tags=["tasks"])
app.include_router(guests.router,   prefix="/api/py/guests",   tags=["guests"])
app.include_router(comms.router,    prefix="/api/py/comms",    tags=["comms"])
app.include_router(ai.router,       prefix="/api/py/ai",       tags=["ai"])
