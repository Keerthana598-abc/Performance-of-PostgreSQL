"""
EXERCISE 8: Demonstrating the N+1 query problem with SQLAlchemy,
and fixing it with joinedload().

This connects to the REAL interview_db database we built and
captures REAL SQL logging output (not fabricated).
"""
import logging
import time
from sqlalchemy import create_engine, Column, Integer, String, ForeignKey, DateTime
from sqlalchemy.orm import declarative_base, relationship, sessionmaker, joinedload

DATABASE_URL = "postgresql+psycopg2://intern:intern123@localhost/interview_db"
engine = create_engine(DATABASE_URL)
Session = sessionmaker(bind=engine)

Base = declarative_base()

class Candidate(Base):
    __tablename__ = "candidates"
    id = Column(Integer, primary_key=True)
    name = Column(String)
    email = Column(String)
    created_at = Column(DateTime)
    sessions = relationship("InterviewSession", back_populates="candidate")

class InterviewSession(Base):
    __tablename__ = "interview_sessions"
    id = Column(Integer, primary_key=True)
    candidate_id = Column(Integer, ForeignKey("candidates.id"))
    status = Column(String)
    started_at = Column(DateTime)
    duration_minutes = Column(Integer)
    candidate = relationship("Candidate", back_populates="sessions")


def count_queries(engine):
    """Attach a counter that tracks how many SQL statements actually hit the DB."""
    counter = {"count": 0}
    from sqlalchemy import event

    @event.listens_for(engine, "before_cursor_execute")
    def _before_cursor_execute(conn, cursor, statement, parameters, context, executemany):
        counter["count"] += 1

    return counter


print("=" * 70)
print("DEMONSTRATING THE N+1 PROBLEM (lazy loading, no joinedload)")
print("=" * 70)

session = Session()
counter = count_queries(engine)
start = time.time()

# Load 100 candidates, then access .sessions for each -> triggers N+1
candidates = session.query(Candidate).limit(100).all()
total_sessions_seen = 0
for c in candidates:
    total_sessions_seen += len(c.sessions)   # <-- each access fires a NEW query

elapsed_n1 = time.time() - start
queries_n1 = counter["count"]
session.close()

print(f"Candidates loaded         : {len(candidates)}")
print(f"Total SQL statements fired: {queries_n1}  (expected ~101: 1 for candidates + 100 for sessions)")
print(f"Total interview sessions  : {total_sessions_seen}")
print(f"Elapsed time              : {elapsed_n1:.4f} sec")

print()
print("=" * 70)
print("FIX: USING joinedload() — single query via SQL JOIN")
print("=" * 70)

session2 = Session()
counter2 = count_queries(engine)
start = time.time()

candidates_fixed = (
    session2.query(Candidate)
    .options(joinedload(Candidate.sessions))
    .limit(100)
    .all()
)
total_sessions_seen_fixed = 0
for c in candidates_fixed:
    total_sessions_seen_fixed += len(c.sessions)  # no extra query now, already loaded

elapsed_fixed = time.time() - start
queries_fixed = counter2["count"]
session2.close()

print(f"Candidates loaded         : {len(candidates_fixed)}")
print(f"Total SQL statements fired: {queries_fixed}  (expected: 1)")
print(f"Total interview sessions  : {total_sessions_seen_fixed}")
print(f"Elapsed time              : {elapsed_fixed:.4f} sec")

print()
print("=" * 70)
print("SUMMARY")
print("=" * 70)
print(f"{'Metric':<28}{'N+1 (lazy)':<18}{'Fixed (joinedload)':<20}")
print(f"{'Queries executed':<28}{queries_n1:<18}{queries_fixed:<20}")
print(f"{'Elapsed time (sec)':<28}{elapsed_n1:<18.4f}{elapsed_fixed:<20.4f}")
print(f"{'Query reduction':<28}{'-':<18}{f'{queries_n1 - queries_fixed} fewer queries':<20}")
