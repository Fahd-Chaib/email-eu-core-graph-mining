// =====================================================================
//  Graph Mining Project - email-Eu-core (SNAP)
//  Neo4j + Cypher + Graph Data Science (GDS 2.x)
//
//  Before running:
//   1. Unzip the two SNAP files and copy them into the database "import"
//      folder (Neo4j Desktop: ... > Open folder > Import):
//        email-Eu-core.txt                    (edges: "src dst", space separated)
//        email-Eu-core-department-labels.txt  (labels: "node department")
//   2. Install the GDS plugin on the database (Neo4j Desktop > Plugins).
//   3. Run the blocks one by one (Neo4j Browser runs one statement at a time).
//
//  Expected reference values are given after each block ("-> expected ...").
//  Louvain / LPA can vary slightly between runs: report YOUR values.
//  Requires Neo4j 5.x (COUNT { } / EXISTS { } subqueries). No APOC needed.
// =====================================================================


// =====================================================================
// PART A - Q3. LOADING
// =====================================================================

// A.0  (optional) start from an empty database
MATCH (n) DETACH DELETE n;

// A.1  Uniqueness constraint = an index on id + no duplicated people
CREATE CONSTRAINT person_id IF NOT EXISTS
FOR (p:Person) REQUIRE p.id IS UNIQUE;

// A.2  Create one :Person node per line of the label file, with its department
LOAD CSV FROM 'file:///email-Eu-core-department-labels.txt' AS row FIELDTERMINATOR ' '
MERGE (p:Person {id: toInteger(row[0])})
SET p.department = toInteger(row[1]);
// -> expected: 1005 nodes created

// A.3  Create one :EMAILED relationship per line of the edge file.
//      CREATE (not MERGE) on purpose: it keeps duplicates if there are any,
//      so that we can detect them in A.5.
LOAD CSV FROM 'file:///email-Eu-core.txt' AS row FIELDTERMINATOR ' '
MATCH (a:Person {id: toInteger(row[0])})
MATCH (b:Person {id: toInteger(row[1])})
CREATE (a)-[:EMAILED]->(b);
// -> expected: 25571 relationships created

// A.4  Raw counts
MATCH (p:Person) RETURN count(p) AS nodes;                 // -> 1005
MATCH ()-[r:EMAILED]->() RETURN count(r) AS edges;         // -> 25571

// A.5  Data quality checks
// (a) Duplicated edges: same (source, target) pair more than once
MATCH (a:Person)-[r:EMAILED]->(b:Person)
WITH a, b, count(r) AS c WHERE c > 1
RETURN count(*) AS duplicated_pairs;                       // -> 0

// (b) Self-loops: a person e-mailing him/herself
MATCH (a:Person)-[r:EMAILED]->(a)
RETURN count(r) AS self_loops;                             // -> 642

// (c) Isolated nodes (no relationship at all)
MATCH (p:Person) WHERE NOT (p)--()
RETURN count(p) AS isolated;                               // -> 0 (before cleaning)

// (d) Nodes whose ONLY relationship is a self-loop
MATCH (p:Person)
WHERE (p)-[:EMAILED]->(p)
  AND NOT EXISTS { MATCH (p)-[:EMAILED]-(q) WHERE q <> p }
RETURN count(p) AS only_self_loop, collect(p.id) AS ids;   // -> 19

// A.6  Cleaning decisions
// Self-loops carry no information about communication BETWEEN people, and
// they would distort degree, triangles and clustering -> delete them.
MATCH (a:Person)-[r:EMAILED]->(a) DELETE r;
// -> 642 relationships deleted

// After that, the 19 people above become isolated. We KEEP them in the
// database (they have a department) but tag the others as :Active and
// run the analysis only on :Active people.
MATCH (p:Person) WHERE (p)--() SET p:Active;
MATCH (p:Person) WHERE NOT p:Active RETURN count(p) AS isolated_after_cleaning; // -> 19
MATCH (p:Active) RETURN count(p) AS active;                // -> 986
MATCH ()-[r:EMAILED]->() RETURN count(r) AS edges_clean;   // -> 24929

// A.7  Reciprocity: share of edges a->b for which b->a also exists
MATCH (a:Person)-[:EMAILED]->(b:Person)
RETURN avg(CASE WHEN (b)-[:EMAILED]->(a) THEN 1.0 ELSE 0.0 END) AS reciprocity; // -> 0.711

// A.8  Department sizes (ground truth)
MATCH (p:Active)
RETURN p.department AS department, count(*) AS size
ORDER BY size DESC LIMIT 10;                               // dept 4 = 109, dept 14 = 92 ...


// =====================================================================
// GDS PROJECTIONS (in-memory graphs)
// =====================================================================

// Directed graph: for in/out degree, betweenness, SCC, PageRank
CALL gds.graph.project(
  'emailDirected',
  'Active',
  {EMAILED: {orientation: 'NATURAL'}}
);
// -> nodeCount 986, relationshipCount 24929

// Undirected simple graph: for triangles, clustering, WCC, communities.
// aggregation SINGLE merges a->b and b->a into ONE undirected edge
// (otherwise reciprocal pairs would be counted twice).
CALL gds.graph.project(
  'emailUndirected',
  {Active: {properties: 'department'}},
  {EMAILED: {orientation: 'UNDIRECTED', aggregation: 'SINGLE'}}
);
// -> nodeCount 986, relationshipCount 32128 (= 2 x 16064 undirected edges)


// =====================================================================
// PART B - Q4. DEGREE
// =====================================================================

// B.1  In / out degree of every person (export as CSV for the plot in Python)
MATCH (p:Active)
RETURN p.id AS id, p.department AS department,
       COUNT { (p)<-[:EMAILED]-() } AS in_degree,
       COUNT { (p)-[:EMAILED]->() } AS out_degree
ORDER BY id;

// B.2  Mean / max
MATCH (p:Active)
WITH COUNT { (p)<-[:EMAILED]-() } AS inD, COUNT { (p)-[:EMAILED]->() } AS outD
RETURN avg(inD) AS mean_in, max(inD) AS max_in,
       avg(outD) AS mean_out, max(outD) AS max_out,
       percentileDisc(inD, 0.5) AS median_in, percentileDisc(outD, 0.5) AS median_out;
// -> mean 25.28 (in = out), max_in 211, max_out 333, median_in 18, median_out 15

// B.3  Undirected degree = number of distinct contacts (in OR out), top 10, with GDS
CALL gds.degree.stream('emailUndirected')
YIELD nodeId, score
WITH gds.util.asNode(nodeId) AS p, toInteger(score) AS contacts
RETURN p.id AS id, p.department AS department, contacts,
       COUNT { (p)<-[:EMAILED]-() } AS in_degree,
       COUNT { (p)-[:EMAILED]->() } AS out_degree
ORDER BY contacts DESC LIMIT 10;
// -> top: 160 (345 contacts, dept 36), 121, 82, 107, 86, 62 (all dept 36), 434, 13, 166, 183

// B.4  Degree stats from GDS
CALL gds.degree.stats('emailUndirected') YIELD centralityDistribution
RETURN centralityDistribution;
// -> mean 32.58, max 345, p50 22


// =====================================================================
// PART B - Q5. COMPONENTS AND DISTANCES
// =====================================================================

// B.5  Weakly connected components (undirected)
CALL gds.wcc.stats('emailUndirected')
YIELD componentCount, componentDistribution
RETURN componentCount, componentDistribution.max AS largest;
// -> 1 component of 986 nodes (20 components / 986 if you include the 19 isolated)

// B.6  Strongly connected components (directed: a can reach b AND b can reach a)
//      GDS >= 2.6 : gds.scc ; older: gds.alpha.scc
CALL gds.scc.stream('emailDirected')
YIELD nodeId, componentId
WITH componentId, count(*) AS size
RETURN count(*) AS scc_count, max(size) AS largest_scc;
// -> 184 SCCs, largest = 803 nodes

// B.7  Average shortest path length on a SAMPLE of 300 random pairs (Cypher only)
MATCH (a:Active) WITH a ORDER BY rand() LIMIT 300
MATCH (b:Active) WHERE a <> b WITH a, b ORDER BY rand()
WITH a, collect(b)[0] AS b
MATCH path = shortestPath((a)-[:EMAILED*..15]-(b))
RETURN avg(length(path)) AS avg_shortest_path, max(length(path)) AS max_in_sample;
// -> about 2.6 (exact value on all pairs, computed in Python: 2.59, diameter 7)

// B.8  Exact eccentricity of the top hub (BFS from node 160) - shows how close he is to everybody
MATCH (s:Active {id: 160})
CALL gds.allShortestPaths.dijkstra.stream('emailUndirected', {sourceNode: s})
YIELD totalCost
RETURN max(totalCost) AS eccentricity, avg(totalCost) AS mean_distance;


// =====================================================================
// PART B - Q6. TRIANGLES AND CLUSTERING
// =====================================================================

CALL gds.triangleCount.stats('emailUndirected')
YIELD globalTriangleCount
RETURN globalTriangleCount;                                // -> 105461

CALL gds.localClusteringCoefficient.stats('emailUndirected')
YIELD averageClusteringCoefficient
RETURN averageClusteringCoefficient;                       // -> 0.407

// Expected number of triangles in a random (Erdos-Renyi) graph with the same n and m:
//   p = m / (n(n-1)/2) ; E[triangles] = C(n,3) * p^3 ; E[clustering] = p
WITH 986.0 AS n, 16064.0 AS m
WITH n, m, m / (n*(n-1)/2) AS p
RETURN p AS density_and_expected_clustering,
       (n*(n-1)*(n-2)/6) * p*p*p AS expected_triangles;
// -> p = 0.0331, expected triangles ~ 5766 => real graph has ~18x more triangles,
//    and clustering 0.407 vs 0.033 (~12x)


// =====================================================================
// PART B - Q7. BETWEENNESS
// =====================================================================

CALL gds.betweenness.stream('emailDirected')
YIELD nodeId, score
WITH gds.util.asNode(nodeId) AS p, score
RETURN p.id AS id, p.department AS department, round(score) AS betweenness,
       COUNT { (p)-[:EMAILED]-() } AS degree_in_plus_out
ORDER BY betweenness DESC LIMIT 10;
// -> 160, 86, 5, 121, 62, 107, 64, 82, 377, 129  (6 of them are also top-10 degree)

// Store it for later (Q11)
CALL gds.betweenness.write('emailDirected', {writeProperty: 'betweenness'});


// =====================================================================
// PART C - Q8. COMMUNITIES
// =====================================================================

// C.1  Louvain (concurrency 1 => reproducible result). 'mutate' stores the
//      result in the in-memory graph so we can compute modularity on it later.
CALL gds.louvain.mutate('emailUndirected', {mutateProperty: 'louvain', concurrency: 1})
YIELD communityCount, modularity, communityDistribution
RETURN communityCount, modularity, communityDistribution;
// -> about 7-8 communities, modularity ~ 0.41

// C.2  Label Propagation
CALL gds.labelPropagation.mutate('emailUndirected', {mutateProperty: 'lpa', concurrency: 1})
YIELD communityCount, ranIterations, didConverge, communityDistribution
RETURN communityCount, ranIterations, didConverge, communityDistribution;
// -> very few communities, one GIANT community (see Q9). Note didConverge.

// C.3  Modularity of the LPA partition, and of the REAL departments (benchmark)
//      (GDS < 2.5: gds.alpha.modularity.stats)
CALL gds.modularity.stats('emailUndirected', {communityProperty: 'lpa'})
YIELD modularity RETURN modularity AS modularity_lpa;
CALL gds.modularity.stats('emailUndirected', {communityProperty: 'department'})
YIELD modularity RETURN modularity AS modularity_departments;   // -> 0.288

// C.3b Write both partitions to the database (needed for the queries below)
CALL gds.graph.nodeProperties.write('emailUndirected', ['louvain', 'lpa']);

// C.4  Size distribution of each partition
MATCH (p:Active)
RETURN p.louvain AS community, count(*) AS size
ORDER BY size DESC;

MATCH (p:Active)
RETURN p.lpa AS community, count(*) AS size
ORDER BY size DESC;


// =====================================================================
// PART C - Q9. LOUVAIN vs LPA (contingency table)
// =====================================================================

MATCH (p:Active)
RETURN p.louvain AS louvain, p.lpa AS lpa, count(*) AS n
ORDER BY n DESC LIMIT 20;
// NMI / ARI between the two partitions: Python notebook


// =====================================================================
// PART C - Q10. DESCRIBE THE LARGEST COMMUNITIES WITH THE DEPARTMENTS
// =====================================================================

// For each Louvain community: size, its 3 main departments, purity
MATCH (p:Active)
WITH p.louvain AS community, p.department AS dept, count(*) AS k
ORDER BY community, k DESC
WITH community, collect({dept: dept, k: k}) AS depts, sum(k) AS size
RETURN community, size,
       depts[0..3] AS top_departments,
       round(1.0 * depts[0].k / size, 2) AS purity
ORDER BY size DESC LIMIT 5;

// How is each department split across communities? (is a department "kept together"?)
MATCH (p:Active)
WITH p.department AS dept, p.louvain AS community, count(*) AS k
ORDER BY dept, k DESC
WITH dept, collect(k) AS ks, sum(k) AS size
RETURN dept, size, round(1.0 * ks[0] / size, 2) AS share_in_main_community
ORDER BY size DESC LIMIT 10;


// =====================================================================
// PART C - Q11. NODES BETWEEN COMMUNITIES
// =====================================================================

// For the top-betweenness people: in how many different Louvain communities
// are their contacts, and what share of contacts is outside their own community?
MATCH (p:Active)
WITH p ORDER BY p.betweenness DESC LIMIT 10
MATCH (p)-[:EMAILED]-(q:Active)
WITH p, collect(DISTINCT q.louvain) AS comms, collect(DISTINCT q) AS contacts
RETURN p.id AS id, p.department AS department, p.louvain AS community,
       round(p.betweenness) AS betweenness, size(contacts) AS contacts,
       size(comms) AS communities_reached,
       round(1.0 * size([c IN contacts WHERE c.louvain <> p.louvain]) / size(contacts), 2) AS share_outside
ORDER BY betweenness DESC;


// =====================================================================
// PART D - D2. NODE SIMILARITY WITH PERSONALIZED PAGERANK
// (random walk with restart: at each step, restart at the source with prob. 0.15)
// =====================================================================

// Run it for 3 sources: 160 (main hub), 511 (ordinary member, dept 0), 484 (dept 4)
MATCH (s:Active {id: 484})
CALL gds.pageRank.stream('emailDirected', {sourceNodes: [s], dampingFactor: 0.85})
YIELD nodeId, score
WITH s, gds.util.asNode(nodeId) AS q, score
WHERE q <> s
RETURN q.id AS id, q.department AS department, q.louvain AS community,
       q.department = s.department AS same_department,
       q.louvain = s.louvain AS same_community,
       EXISTS { (s)-[:EMAILED]->(q) } AS already_contact,
       round(score, 4) AS ppr
ORDER BY ppr DESC LIMIT 10;

// Use case: recommend people that s does NOT already e-mail ("you may want to cc ...")
MATCH (s:Active {id: 511})
CALL gds.pageRank.stream('emailDirected', {sourceNodes: [s], dampingFactor: 0.85})
YIELD nodeId, score
WITH s, gds.util.asNode(nodeId) AS q, score
WHERE q <> s AND NOT EXISTS { (s)-[:EMAILED]-(q) }
RETURN q.id AS recommended, q.department AS department, round(score, 4) AS ppr
ORDER BY ppr DESC LIMIT 5;


// =====================================================================
// CLEAN UP the in-memory graphs at the end
// =====================================================================
CALL gds.graph.drop('emailDirected');
CALL gds.graph.drop('emailUndirected');
