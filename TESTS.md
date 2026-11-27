# Apply and test (run on BOTH PCs; the tunnel must be up)

    cp -r patch/ansible/* ansible/          # from the folder that contains this file
    # paste config-additions.yml at the end of config.yml
    vagrant provision                       # idempotent; first run restarts MySQL and resets the visits table

## 1. Replication running (expect Yes / Yes and empty errors)
    vagrant ssh db -c "sudo mysql -e 'SHOW REPLICA STATUS\G' | grep -E 'Source_Host|Replica_(IO|SQL)_Running:|Last_(IO|SQL)_Error:'"

## 2. Same data on both sides
    curl -s http://<WAN of site A> | grep -i visits
    curl -s http://<WAN of site B> | grep -i visits      # same count (+1 per call), from either site
    vagrant ssh db -c "sudo mysql -e 'SELECT id,client_ip FROM appdb.visits ORDER BY id DESC LIMIT 5'"   # odd ids = A, even ids = B

## 3. Web failover to the other site
    vagrant halt web                                     # local web down
    curl -s http://<WAN of your site> | grep -iE 'Site|Web server'   # still answers, 'Web server' is the OTHER site's web VM
    vagrant up web --no-provision                        # traffic returns to the local web VM

## 4. DB failover (bonus)
    vagrant ssh db -c "sudo systemctl stop mysql"
    curl -s http://<WAN of your site> | grep -i 'MySQL server'       # now the other site's db
    vagrant ssh db -c "sudo systemctl start mysql"                   # replication catches up by itself

## If replication stops
    vagrant ssh db -c "sudo mysql -e 'SHOW REPLICA STATUS\G'" | grep -E 'Error|Running'
    # 'Connect' / 'timed out' -> tunnel or firewall (TCP 3306 between 10.x db VMs); 'Duplicate entry' -> truncate visits on BOTH sides, then:
    #   STOP REPLICA; RESET REPLICA ALL;  and run `vagrant provision db` again
